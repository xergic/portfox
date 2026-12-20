import PortfoxKit
import SwiftUI

/// Live memory and CPU readouts, each reading the sample itself.
///
/// Both are resampled on every tick, so whichever view reads one is invalidated
/// every tick. Keeping the read in a leaf means a tick redraws a `Text` rather
/// than the pane, the detail card or the whole process tree that would otherwise
/// contain the read.

/// Total for every visible service, in the dashboard's summary line.
struct WatchedMemoryLabel: View {
    @Environment(AppState.self) private var state

    var body: some View {
        let bytes = state.watchedMemoryBytes
        if bytes > 0 {
            SummaryCount(value: ByteFormat.short(bytes), label: "watched", dot: Theme.tertiaryText)
        }
    }
}

/// What the last stops gave back, until `FreedMemory` clears it.
struct FreedMemoryLabel: View {
    @Environment(AppState.self) private var state

    var body: some View {
        let bytes = state.freedMemory.bytes
        if bytes > 0 {
            SummaryCount(value: "~" + ByteFormat.short(bytes), label: "freed", dot: Theme.success)
                .transition(.opacity)
        }
    }
}

/// One process's memory, shown on a row of the process tree.
struct ProcessMemoryLabel: View {
    @Environment(AppState.self) private var state
    let pid: pid_t

    var body: some View {
        if let bytes = state.memory(of: pid) {
            Text(ByteFormat.short(bytes))
                .font(.portSubtitle)
                .foregroundStyle(Theme.tertiaryText)
        }
    }
}

struct ResidentMemoryRow: View {
    @Environment(AppState.self) private var state
    let pid: pid_t

    var body: some View {
        LabeledRow(label: "Resident memory", value: state.memory(of: pid).map(ByteFormat.short))
    }
}

/// Keep sampling reads local to the strip. A container's forwarder belongs
/// to the whole daemon, so the detail pane only shows this for host processes.
struct ServiceMetrics: View {
    @Environment(AppState.self) private var state
    let pid: pid_t
    let uptime: String?

    var body: some View {
        HStack(spacing: 0) {
            metric("Resident memory", state.memory(of: pid).map(ByteFormat.short))
            if state.showsCPU {
                CardDivider()
                metric("CPU", state.cpu(ofServiceAt: pid).map(CPUFormat.short))
            }
            if let uptime {
                CardDivider()
                metric("Uptime", uptime)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 12)
        .background(CardBackground())
    }

    private func metric(_ label: LocalizedStringKey, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.portCaption)
                .foregroundStyle(Theme.secondaryText)
            Text(value ?? "—")
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.primaryText)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One service's CPU, listener and workers together, shown on a list row.
struct ServiceCPULabel: View {
    @Environment(AppState.self) private var state
    let pid: pid_t

    var body: some View {
        if let percent = state.cpu(ofServiceAt: pid) {
            // One width from 0% to 100%. The row's one-or-two-line choice is
            // measured with this label in it, so a reading crossing a digit
            // boundary flipped a compact row's layout on the sampling tick.
            Text(CPUFormat.short(percent))
                .font(.portCaption)
                .monospacedDigit()
                .foregroundStyle(percent >= 100 ? Theme.danger : Theme.tertiaryText)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: Theme.Metrics.cpuLabelWidth, alignment: .leading)
        }
    }
}

/// One process's CPU, shown on a row of the process tree.
struct ProcessCPULabel: View {
    @Environment(AppState.self) private var state
    let pid: pid_t

    var body: some View {
        if let percent = state.cpu(of: pid) {
            Text(CPUFormat.short(percent))
                .font(.portSubtitle)
                .foregroundStyle(Theme.tertiaryText)
        }
    }
}

enum CPUFormat {
    /// Percent of one core, as Activity Monitor reports it, so a service using
    /// four of them reads 400%.
    static func short(_ percent: Int) -> String { percent.formatted(.percent.grouping(.never)) }
}
