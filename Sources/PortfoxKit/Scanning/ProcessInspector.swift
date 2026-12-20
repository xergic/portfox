import Darwin
import Foundation

/// Reads process metadata through libproc and sysctl. No subprocesses.
///
/// Every lookup can fail. Hardened-runtime and Apple-signed processes refuse
/// `proc_pidinfo` from a non-root caller, so each accessor returns an optional and
/// the caller degrades rather than dropping the service.
public struct ProcessInspector: Sendable {
    public init() {}

    /// Skeleton of every process on the machine: pid, parent, owner and start
    /// time, in one syscall.
    ///
    /// `proc_listallpids` is not used because it under-reports badly. On this
    /// machine it returned 159 of 641 processes, which silently orphaned most
    /// listeners. `sysctl(KERN_PROC_ALL)` is what `ps` itself uses.
    ///
    /// Executable path, argv and cwd are deliberately absent. They cost three
    /// syscalls each and are only needed for listeners and their ancestors.
    public func processSkeleton() -> [ProcessSnapshot] {
        allProcesses().compactMap { entry in
            let pid = entry.kp_proc.p_pid
            guard pid > 0 else { return nil }
            let started = entry.kp_proc.p_un.__p_starttime
            return ProcessSnapshot(
                pid: pid,
                parentPID: entry.kp_eproc.e_ppid,
                processGroupID: entry.kp_eproc.e_pgid,
                uid: entry.kp_eproc.e_ucred.cr_uid,
                startTime: Date(timeIntervalSince1970: TimeInterval(started.tv_sec))
            )
        }
    }

    /// The kernel's 16-character name of every process, from one sysctl. Enough
    /// to tell whether any `codex` runs without a libproc call per process.
    public func runningProcessNames() -> Set<String> {
        Set(allProcesses().map { entry in
            withUnsafeBytes(of: entry.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        })
    }

    private func allProcesses() -> ArraySlice<kinfo_proc> {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0, size > 0 else { return [] }

        let stride = MemoryLayout<kinfo_proc>.stride
        // Processes can be created between sizing and reading, so ask for headroom.
        var entries = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 64)
        var readSize = entries.count * stride
        let status = entries.withUnsafeMutableBytes { pointer in
            sysctl(&mib, 4, pointer.baseAddress, &readSize, nil, 0)
        }
        guard status == 0 else { return [] }
        return entries.prefix(readSize / stride)
    }

    public func snapshot(pid: pid_t) -> ProcessSnapshot? {
        guard let bsd = bsdInfo(pid: pid) else { return nil }
        let parsed = procArgs(pid: pid).map(Self.split)
        let environment = parsed.map { Self.environment(after: $0.rest) } ?? []
        let domain = Self.localfoxDomain(in: environment)
        return ProcessSnapshot(
            pid: pid,
            parentPID: pid_t(bsd.pbi_ppid),
            processGroupID: pid_t(bsd.pbi_pgid),
            uid: bsd.pbi_uid,
            startTime: Date(timeIntervalSince1970: TimeInterval(bsd.pbi_start_tvsec)),
            executablePath: executablePath(pid: pid),
            arguments: parsed?.arguments ?? [],
            workingDirectory: workingDirectory(pid: pid),
            localfoxDomain: domain,
            // Localfox can pass on an unrelated agent session from its cached login shell.
            agentSession: domain == nil ? AgentSessionMarker(environment: environment) : nil
        )
    }

    /// Identity of whatever currently occupies `pid`, or nil when nothing does.
    ///
    /// `kill(pid, 0)` only proves a pid is occupied, not that it is occupied by
    /// the same process. That distinction is the whole defence against signalling
    /// a recycled pid.
    public func currentIdentity(pid: pid_t) -> String? {
        guard let bsd = bsdInfo(pid: pid) else { return nil }
        return ProcessSnapshot.identity(
            pid: pid,
            startTime: Date(timeIntervalSince1970: TimeInterval(bsd.pbi_start_tvsec))
        )
    }

    /// True when `pid` still hosts the exact process the snapshot describes.
    public func isSameProcessAlive(_ snapshot: ProcessSnapshot) -> Bool {
        currentIdentity(pid: snapshot.pid) == snapshot.identity
    }

    // MARK: - Individual lookups

    func bsdInfo(pid: pid_t) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        let written = withUnsafeMutablePointer(to: &info) {
            proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, $0, size)
        }
        return written == size ? info : nil
    }

    /// Resident set size and cumulative CPU time, from one `proc_pidinfo` call.
    /// Sampled on its own rather than as part of a snapshot, for the reason given
    /// on `ProcessSnapshot`.
    public func taskSample(pid: pid_t) -> TaskSample? {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        let written = withUnsafeMutablePointer(to: &info) {
            proc_pidinfo(pid, PROC_PIDTASKINFO, 0, $0, size)
        }
        guard written == size else { return nil }
        return TaskSample(
            residentBytes: info.pti_resident_size,
            cpuNanoseconds: info.pti_total_user &+ info.pti_total_system
        )
    }

    /// Remote ports of the established TCP connections `pid` holds on `port`.
    ///
    /// libproc rather than `lsof`, because this runs for every agent-started
    /// server on every tick, and a subprocess per server per tick is the cost
    /// the scanner exists to avoid. A closed connection has no descriptor, so a
    /// request that came and went between two calls is invisible here.
    public func connectionPeers(pid: pid_t, port: Int) -> Set<Int> {
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return [] }

        let stride = MemoryLayout<proc_fdinfo>.stride
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / stride + 16)
        let read = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &descriptors, Int32(descriptors.count * stride))
        guard read > 0 else { return [] }

        var peers: Set<Int> = []
        for descriptor in descriptors.prefix(Int(read) / stride)
        where descriptor.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let infoSize = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, descriptor.proc_fd, PROC_PIDFDSOCKETINFO, &info, infoSize) == infoSize,
                  info.psi.soi_kind == SOCKINFO_TCP,
                  info.psi.soi_proto.pri_tcp.tcpsi_state == Int32(TSI_S_ESTABLISHED)
            else { continue }

            let addresses = info.psi.soi_proto.pri_tcp.tcpsi_ini
            // Both ports sit in network byte order inside an Int32.
            guard Self.hostPort(addresses.insi_lport) == port else { continue }
            peers.insert(Self.hostPort(addresses.insi_fport))
        }
        return peers
    }

    private static func hostPort(_ raw: Int32) -> Int {
        Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: raw)))
    }

    public func executablePath(pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return Self.string(fromNulTerminated: buffer)
    }

    /// Working directory. Fails for hardened-runtime processes, which is expected.
    public func workingDirectory(pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        let written = withUnsafeMutablePointer(to: &info) {
            proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, $0, size)
        }
        guard written == size else { return nil }
        return withUnsafePointer(to: &info.pvi_cdir.vip_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
    }

    /// Full argv, read the same way `ps` reads it.
    public func arguments(pid: pid_t) -> [String] {
        guard let raw = procArgs(pid: pid) else { return [] }
        return Self.parseProcArgs(raw)
    }

    private func procArgs(pid: pid_t) -> [UInt8]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }

        var buffer = [UInt8](repeating: 0, count: size)
        let status = buffer.withUnsafeMutableBytes { pointer -> Int32 in
            sysctl(&mib, 3, pointer.baseAddress, &size, nil, 0)
        }
        guard status == 0 else { return nil }
        return Array(buffer.prefix(size))
    }

    /// Decodes a C buffer up to its first NUL.
    static func string(fromNulTerminated buffer: [CChar]) -> String? {
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        guard !bytes.isEmpty else { return nil }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// `LOCALFOX_HOST` from the environment block, when it names a `.localhost`
    /// host. Any process can set any variable, so a value that is not one never
    /// becomes a URL Portfox would open.
    static func localfoxDomain(in environment: [String]) -> String? {
        let key = "LOCALFOX_HOST="
        guard let entry = environment.last(where: { $0.hasPrefix(key) }) else { return nil }

        let value = entry.dropFirst(key.count).lowercased()
        let labels = value.split(separator: ".", omittingEmptySubsequences: false)
        let isHost = labels.count >= 2 && labels.last == "localhost" && labels.allSatisfy { label in
            !label.isEmpty && label.count <= 63 && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
        return isHost ? value : nil
    }

    /// `KERN_PROCARGS2` layout: `Int32 argc`, the executable path, alignment NULs,
    /// then `argc` NUL-terminated arguments, then the environment.
    static func parseProcArgs(_ buffer: [UInt8]) -> [String] {
        split(buffer).arguments
    }

    /// The environment entries alone. Read after the arguments, never searched
    /// for in the whole buffer, so `grep CODEX_THREAD_ID=x` is not a Codex child.
    /// The block ends at its first empty entry, before the kernel's own strings.
    static func environment(in buffer: [UInt8]) -> [String] {
        environment(after: split(buffer).rest)
    }

    private static func environment(after arguments: ArraySlice<UInt8>) -> [String] {
        var rest = arguments
        while rest.first == 0 { rest = rest.dropFirst() }
        return rest.split(separator: 0, omittingEmptySubsequences: false)
            .prefix { !$0.isEmpty }
            .map { String(decoding: $0, as: UTF8.self) }
    }

    private static func split(_ buffer: [UInt8]) -> (arguments: [String], rest: ArraySlice<UInt8>) {
        let headerSize = MemoryLayout<Int32>.size
        guard buffer.count > headerSize else { return ([], []) }

        let argc = buffer.prefix(headerSize).withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        guard argc > 0 else { return ([], []) }

        var index = headerSize
        // Skip the executable path.
        while index < buffer.count, buffer[index] != 0 { index += 1 }
        // Skip the alignment NULs that follow it.
        while index < buffer.count, buffer[index] == 0 { index += 1 }

        var arguments: [String] = []
        var current: [UInt8] = []
        while index < buffer.count, arguments.count < Int(argc) {
            let byte = buffer[index]
            if byte == 0 {
                arguments.append(String(decoding: current, as: UTF8.self))
                current.removeAll(keepingCapacity: true)
            } else {
                current.append(byte)
            }
            index += 1
        }
        if arguments.count < Int(argc), !current.isEmpty {
            arguments.append(String(decoding: current, as: UTF8.self))
        }
        return (arguments, buffer[index...])
    }
}
