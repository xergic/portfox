#!/usr/bin/env python3
"""Fetch framework logos from simple-icons, and coding agent marks from LobeHub
Icons, into the app asset catalogue.

simple-icons paths are CC0 and LobeHub Icons are MIT. The trademarks remain the
property of their owners, and are used here only to identify the software each
service is running and the agent that started it.

Run from the repository root:  python3 Tools/fetch-icons.py
"""
import json
import pathlib
import re
import shutil
import subprocess
import sys
import urllib.error
import urllib.request

RAW = "https://raw.githubusercontent.com/simple-icons/simple-icons/develop/icons/{}.svg"
DATA = "https://raw.githubusercontent.com/simple-icons/simple-icons/develop/data/simple-icons.json"

# ServiceType.rawValue -> (simple-icons slug, simple-icons title)
ICONS = {
    "vite": ("vite", "Vite"),
    "nextJS": ("nextdotjs", "Next.js"),
    "nuxt": ("nuxt", "Nuxt"),
    "astro": ("astro", "Astro"),
    "svelteKit": ("svelte", "Svelte"),
    "remix": ("reactrouter", "React Router"),
    "angular": ("angular", "Angular"),
    "nestJS": ("nestjs", "NestJS"),
    "storybook": ("storybook", "Storybook"),
    "expo": ("expo", "Expo"),
    "metro": ("react", "React"),
    "node": ("nodedotjs", "Node.js"),
    "bun": ("bun", "Bun"),
    "deno": ("deno", "Deno"),
    "wrangler": ("cloudflareworkers", "Cloudflare Workers"),
    "fastAPI": ("fastapi", "FastAPI"),
    "django": ("django", "Django"),
    "flask": ("flask", "Flask"),
    "uvicorn": ("gunicorn", "Gunicorn"),
    "python": ("python", "Python"),
    "postgres": ("postgresql", "PostgreSQL"),
    "mysql": ("mysql", "MySQL"),
    "mongodb": ("mongodb", "MongoDB"),
    "redis": ("redis", "Redis"),
    "meilisearch": ("meilisearch", "Meilisearch"),
    "elasticsearch": ("elasticsearch", "Elasticsearch"),
    "minio": ("minio", "MinIO"),
    "rabbitmq": ("rabbitmq", "RabbitMQ"),
    "springBoot": ("springboot", "Spring Boot"),
    "quarkus": ("quarkus", "Quarkus"),
    "tomcat": ("apachetomcat", "Apache Tomcat"),
    "ktor": ("ktor", "Ktor"),
    # simple-icons carries no Java mark, for trademark reasons.
    "java": ("openjdk", "OpenJDK"),
    "dotnet": ("dotnet", ".NET"),
    "aspNet": ("dotnet", ".NET"),
    "ruby": ("ruby", "Ruby"),
    "rails": ("rubyonrails", "Ruby on Rails"),
    "php": ("php", "PHP"),
    "laravel": ("laravel", "Laravel"),
    "symfony": ("symfony", "Symfony"),
    "go": ("go", "Go"),
    "rust": ("rust", "Rust"),
    "gunicorn": ("gunicorn", "Gunicorn"),
    "streamlit": ("streamlit", "Streamlit"),
    "jupyter": ("jupyter", "Jupyter"),
    "kafka": ("apachekafka", "Apache Kafka"),
    "clickhouse": ("clickhouse", "ClickHouse"),
    "qdrant": ("qdrant", "Qdrant"),
    "nats": ("natsdotio", "NATS.io"),
    "nginx": ("nginx", "nginx"),
    "caddy": ("caddy", "Caddy"),
    "docker": ("docker", "Docker"),
    "ngrok": ("ngrok", "ngrok"),
    "grafana": ("grafana", "Grafana"),
    "prometheus": ("prometheus", "Prometheus"),
    "ollama": ("ollama", "Ollama"),
    "pocketbase": ("pocketbase", "PocketBase"),
    "temporal": ("temporal", "Temporal"),
    "prismaStudio": ("prisma", "Prisma"),
    "claudeCodePlugin": ("claude", "Claude"),
}

# Types with no usable brand mark. They render `ServiceType.fallbackSymbol`.
# The reason matters: without it somebody eventually "fixes" one of these by
# guessing a slug, and two of the guesses below are actively wrong.
NO_BRAND_ICON = {
    "unknown": "renders the SF Symbol fallback by design",
    "mailpit": "no simple-icons entry",
    "mailhog": "no simple-icons entry",
    "micronaut": "no simple-icons entry",
    "valkey": "no simple-icons entry",
    "memcached": "no simple-icons entry",
    "typesense": "no simple-icons entry",
    "sinatra": "no simple-icons entry",
    "puma": "the simple-icons `puma` slug is the shoe brand, not the Ruby server",
    "flower": "the simple-icons `flower` slug is flower.ai, not Celery Flower",
    "uvicorn": "gives up the Gunicorn mark it borrowed, now that gunicorn is a real type",
}

# A near-black brand colour is invisible on the dark appearance, and a near-white
# one is invisible on the light appearance. Each is flipped to the other end for
# the appearance that cannot show it, which is how the vendors themselves present
# these marks. HSL lightness rather than relative luminance, because luminance
# under-rates saturated brand colours such as Angular red.
LIGHTNESS_FLOOR = 0.25
LIGHTNESS_CEILING = 0.9
# What a too-dark mark becomes on dark, and a too-light mark on light.
DARK_APPEARANCE_INK = "FFFFFF"
LIGHT_APPEARANCE_INK = "1B1B1F"

DESTINATION = pathlib.Path("App/Portfox/Resources/Assets.xcassets/Services")

# AgentKind.rawValue -> (LobeHub Icons name, colour). simple-icons carries no
# OpenAI, Antigravity or Grok mark, so the agents come from one set that has all
# of them, pinned so a redraw upstream cannot change a badge unseen.
# A colour of None is the single-colour mark as a template, which the badge draws
# in the text colour, so one file serves both appearances. "color" takes the
# vendor's colour variant as drawn. Codex's colour variant is an app-icon tile
# with a small mark inside, so its single-colour mark gets the tile's gradient.
LOBEHUB = "https://unpkg.com/@lobehub/icons-static-svg@1.107.0/icons/{}.svg"
CODEX_GRADIENT = ("#B1A7FF", "#7A9DFF", "#3941FF")
AGENT_ICONS = {
    "claudeCode": ("claude", "color"),
    "codex": ("codex", CODEX_GRADIENT),
    "antigravity": ("antigravity", "color"),
    "openCode": ("opencode", None),
    "geminiCLI": ("gemini", "color"),
    "cursor": ("cursor", None),
    "grokBuild": ("grok", None),
}
# Points the badge draws a mark at, for the PNG fallback below.
AGENT_POINTS = 16
AGENT_DESTINATION = pathlib.Path("App/Portfox/Resources/Assets.xcassets/Agents")

CONTENTS = {
    "images": [],
    "info": {"author": "xcode", "version": 1},
    "properties": {"preserves-vector-representation": True, "template-rendering-intent": "original"},
}


def normalise(title: str) -> str:
    """simple-icons' own slug rule. A dot becomes the word, so ".NET" is
    "dotnet" and "NATS.io" is "natsio" only if you forget this step."""
    return re.sub(r"[^a-z0-9]", "", title.lower().replace(".", "dot"))


def fetch(url: str) -> bytes:
    with urllib.request.urlopen(url, timeout=30) as response:
        return response.read()


def lightness(hex_colour: str) -> float:
    channels = [int(hex_colour[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return (max(channels) + min(channels)) / 2


def service_types() -> list[str]:
    """Every `case` in ServiceType, so a new one cannot ship without an icon decision."""
    source = pathlib.Path("Sources/PortfoxKit/Model/ServiceType.swift").read_text()
    body = source.split("public enum ServiceType", 1)[1].split("public var displayName", 1)[0]
    return re.findall(r"^\s*case (\w+)$", body, re.M)


def fills(hex_colour: str) -> tuple[str, str]:
    """The mark's fill for the light appearance and for the dark one."""
    level = lightness(hex_colour)
    light = LIGHT_APPEARANCE_INK if level > LIGHTNESS_CEILING else hex_colour
    dark = DARK_APPEARANCE_INK if level < LIGHTNESS_FLOOR else hex_colour
    return light, dark


def paint(svg: str, fill: str) -> str:
    return svg.replace("<path", f'<path fill="#{fill}"', 1)


def write_imageset(service: str, slug: str, svg: str, hex_colour: str) -> tuple[str, str]:
    """One file when a single fill serves both appearances, two when it cannot.
    The unqualified entry is the light one: an asset with only a dark variant has
    nothing to draw anywhere else, including in the icon picker's own chrome."""
    imageset = DESTINATION / f"service-{service}.imageset"
    imageset.mkdir(exist_ok=True)
    light_fill, dark_fill = fills(hex_colour)

    images = [{"filename": f"{slug}.svg", "idiom": "universal"}]
    (imageset / f"{slug}.svg").write_text(paint(svg, light_fill))

    if dark_fill != light_fill:
        images.append({
            "appearances": [{"appearance": "luminosity", "value": "dark"}],
            "filename": f"{slug}-dark.svg",
            "idiom": "universal",
        })
        (imageset / f"{slug}-dark.svg").write_text(paint(svg, dark_fill))

    (imageset / "Contents.json").write_text(json.dumps({**CONTENTS, "images": images}, indent=2))

    # A mark that stops needing two fills would otherwise keep an orphaned file
    # in the catalogue forever, and Xcode warns about every one of them.
    referenced = {image["filename"] for image in images}
    for stale in imageset.glob("*.svg"):
        if stale.name not in referenced:
            stale.unlink()

    return light_fill, dark_fill


def agent_kinds() -> list[str]:
    """Every `case` in AgentKind, so a new agent cannot ship without a mark."""
    source = pathlib.Path("Sources/PortfoxKit/Scanning/Lineage.swift").read_text()
    body = source.split("public enum AgentKind", 1)[1].split("public var displayName", 1)[0]
    return re.findall(r"^\s*case (\w+)$", body, re.M)


NUMBER = re.compile(r"[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?")


def spaced_arcs(path: str) -> str:
    """Minified paths pack an arc's two flags against its next number, as in
    `a.5.5 0 00-.4.7`. CoreSVG reads `00` as one float and drops the arc, which
    cost Codex's and Gemini's marks pieces of their outline."""
    out: list[str] = []
    i, command, index = 0, "", 0
    while i < len(path):
        char = path[i]
        if char.isalpha():
            command, index = char, 0
            out.append(char)
            i += 1
        elif char in " ,\t\n":
            i += 1
        elif command in "aA" and index % 7 in (3, 4):
            out.append(f" {char}")
            index, i = index + 1, i + 1
        else:
            number = NUMBER.match(path, i)
            if number is None:
                raise ValueError(f"unparseable path at {i}: {path[i:i + 20]!r}")
            out.append(f" {number.group()}")
            index, i = index + 1, number.end()
    return "".join(out).strip()


def write_agent_imageset(kind: str, name: str, svg: str, colour) -> None:
    """`1em` sizes and `currentColor` mean nothing to the asset compiler."""
    svg = re.sub(r'\sd="([^"]*)"', lambda match: f' d="{spaced_arcs(match.group(1))}"', svg)
    svg = re.sub(r'\s(height|width)="1em"', r' \1="24"', svg)
    svg = re.sub(r'\sstyle="[^"]*"', "", svg)
    if isinstance(colour, tuple):
        stops = "".join(f'<stop offset="{i / (len(colour) - 1):g}" stop-color="{c}"/>' for i, c in enumerate(colour))
        gradient = f'<defs><linearGradient gradientUnits="userSpaceOnUse" id="fill" x1="12" x2="12" y1="0" y2="24">{stops}</linearGradient></defs>'
        svg = svg.replace('fill="currentColor"', 'fill="url(#fill)"').replace("</svg>", f"{gradient}</svg>")
    else:
        svg = svg.replace('fill="currentColor"', 'fill="#000000"')
    imageset = AGENT_DESTINATION / f"agent-{kind}.imageset"
    if imageset.exists():
        shutil.rmtree(imageset)
    imageset.mkdir(parents=True)
    # CoreSVG ignores filters, and Antigravity's mark is blurred colour blobs, so
    # a filtered mark ships as PNGs that librsvg renders.
    if "<filter" in svg:
        images = []
        for scale in (1, 2, 3):
            filename = f"{name}@{scale}x.png"
            subprocess.run(
                ["rsvg-convert", "-w", str(AGENT_POINTS * scale), "-o", str(imageset / filename)],
                input=svg.encode(), check=True,
            )
            images.append({"filename": filename, "idiom": "universal", "scale": f"{scale}x"})
    else:
        (imageset / f"{name}.svg").write_text(svg)
        images = [{"filename": f"{name}.svg", "idiom": "universal"}]
    contents = {
        **CONTENTS,
        "images": images,
        "properties": {
            "preserves-vector-representation": True,
            "template-rendering-intent": "template" if colour is None else "original",
        },
    }
    (imageset / "Contents.json").write_text(json.dumps(contents, indent=2))


def fetch_agents() -> list[tuple[str, str]]:
    AGENT_DESTINATION.mkdir(parents=True, exist_ok=True)
    (AGENT_DESTINATION / "Contents.json").write_text(
        json.dumps({"info": {"author": "xcode", "version": 1}, "properties": {"provides-namespace": False}}, indent=2)
    )
    failures: list[tuple[str, str]] = []
    for kind, (name, colour) in AGENT_ICONS.items():
        variant = f"{name}-color" if colour == "color" else name
        try:
            write_agent_imageset(kind, name, fetch(LOBEHUB.format(variant)).decode(), colour)
            print(f"{kind:14} {name}")
        except urllib.error.HTTPError as error:
            failures.append((kind, f"{variant}.svg: HTTP {error.code}"))
    failures += [(kind, "not in AGENT_ICONS") for kind in agent_kinds() if kind not in AGENT_ICONS]
    return failures


def main() -> int:
    data = json.loads(fetch(DATA))
    # Slug first, title second. simple-icons carries an explicit `slug` only when
    # it differs from the normalised title, so looking up by title alone breaks
    # every time a project is renamed upstream.
    by_slug = {icon.get("slug") or normalise(icon["title"]): icon["hex"] for icon in data}
    by_title = {icon["title"]: icon["hex"] for icon in data}

    DESTINATION.mkdir(parents=True, exist_ok=True)
    (DESTINATION / "Contents.json").write_text(
        json.dumps({"info": {"author": "xcode", "version": 1}, "properties": {"provides-namespace": False}}, indent=2)
    )

    # Collected, not raised. Aborting mid-run used to leave the catalogue half
    # updated, and a skipped icon keeps whatever was fetched last time, so one
    # dead slug can never delete a working logo.
    failures: list[tuple[str, str]] = []
    # Several services share one mark: aspNet borrows .NET's and uvicorn used to
    # borrow Gunicorn's. Keyed by slug, so a shared mark is fetched once.
    fetched: dict[str, str] = {}

    for service, (slug, title) in ICONS.items():
        hex_colour = by_slug.get(slug) or by_title.get(title)
        if hex_colour is None:
            failures.append((service, f"no colour for slug {slug!r} or title {title!r}"))
            continue

        if slug not in fetched:
            try:
                fetched[slug] = fetch(RAW.format(slug)).decode()
            except urllib.error.HTTPError as error:
                failures.append((service, f"{slug}.svg: HTTP {error.code}"))
                continue
        svg = fetched[slug]

        light_fill, dark_fill = write_imageset(service, slug, svg, hex_colour)
        print(f"{service:14} {slug:20} light #{light_fill}  dark #{dark_fill}")

    failures += fetch_agents()

    declared = set(ICONS) | set(NO_BRAND_ICON)
    undeclared = [name for name in service_types() if name not in declared]

    for service, reason in failures:
        print(f"! {service}: {reason}", file=sys.stderr)
    for service in undeclared:
        print(f"! {service}: in neither ICONS nor NO_BRAND_ICON", file=sys.stderr)

    return 1 if failures or undeclared else 0


if __name__ == "__main__":
    sys.exit(main())
