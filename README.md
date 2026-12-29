# FullSilk

A fast, native macOS Markdown editor written in **[Silk](https://github.com/silk-lang/silk)** and native **AppKit / TextKit** — no Electron, no WebView, and a ~4.2 MB native Apple Silicon app bundle.

![FullSilk Split Editor (Dark)](docs/screenshots/split-dark.png)

## Highlights

- **Pure Native macOS Performance**: Core engines (Markdown, syntax highlighting, LaTeX math, Mermaid diagrams, tables, themes, find/replace, CLI, Unix socket IPC, and MCP server) are compiled directly to native ARM64 machine code with **Silk**, bridged via C ABI to a lightweight Objective-C AppKit/TextKit host.
- **Four Writing Modes**: Switch seamlessly between **Source** (`⌘1`), **Split** (`⌘2`), **Preview** (`⌘3`), and **Visual** (`⌘4`), with synchronized scrolling, a draggable 6-dot split grip, vertical/horizontal split, pane swapping, and pop-out windows.
- **Rich Markdown & GitHub Flavored Markdown**:
  - Live syntax highlighting for 40+ languages (including Silk, Rust, C/C++, Swift, Go, Zig, TypeScript, Python, Ruby, SQL, HTML/CSS, Diff, and more) in both Source and Preview code cards.
  - Native **LaTeX math** typesetting (`$...$` inline and `$$...$$` display blocks) rendered directly to theme-tinted SVG.
  - Native **Mermaid** diagram layout engine (flowcharts with chained & cyclic edges, sequence diagrams, pie charts, class/state/ER/Gantt/mindmap/C4 and more) rendered to theme-tinted SVG.
  - Interactive GFM task checkboxes, GitHub callouts (`NOTE`, `TIP`, `IMPORTANT`, `WARNING`, `CAUTION`), keycap pills, footnotes, `<mark>` highlights, collapsible `<details>` sections, YAML frontmatter properties, emoji shortcodes, and smart pipe-table alignment.
  - Smart `Return` list/task/quote continuation, `Option+Return` `<br>` inside table cells, `/` slash commands, HTML-to-Markdown rich paste sanitizer, and standalone HTML5 export.
- **Themes & WCAG 2.2 Contrast Checker**:
  - 48 bundled palettes across 22 theme families with automatic System Light/Dark pairing.
  - Built-in **Theme Builder** with live split preview and 34 automated WCAG 2.2 contrast checks across surfaces, prose, icons, and syntax tokens.
- **Local CLI & MCP Server**:
  - Opt-in local Unix domain socket agent API (`Read Only` or `Read & Edit`, same-user `getpeereid` verified) with revision & overlap safety.
  - Built-in `fullsilk` CLI and JSON-RPC 2.0 **MCP stdio server** (`fullsilk mcp` / `fullsilk mcp --edit`) for AI agent integration.

## Screenshots

### Start Screen
![FullSilk Start Screen](docs/screenshots/start-screen.png)

### LaTeX Equations & Mermaid Diagrams
![LaTeX Equations and Mermaid Diagrams](docs/screenshots/figures-equations.png)

### Light Theme
![FullSilk Light Theme](docs/screenshots/split-light.png)

### Settings & Appearance
![FullSilk Settings](docs/screenshots/settings-appearance.png)

## Architecture

| Layer | Location | Responsibilities |
| :--- | :--- | :--- |
| **Silk Core (22 modules)** | `src/*.silk` | Markdown/GFM parser, syntax highlighter, LaTeX math SVG typesetter, Mermaid SVG layout engine, SVG theme tinting, WCAG 2.2 contrast engine, 17-color theme system, YAML frontmatter, table formatter, HTML paste converter, smart editing & slash commands, UTF-16 regex/literal find & replace, HTML5 exporter, POSIX Unix socket IPC, local agent dispatcher, CLI, and MCP server |
| **macOS Host (7 files)** | `macos/*.m`, `macos/*.h` | Frameless macOS window chrome, Start screen, TextKit 1 source & preview views, custom card/gutter/keycap/checkbox drawing, Settings window & Theme Builder, popovers, image cache & lightbox |
| **Resources & Packaging** | `resources/` | Bundled theme gallery (`Themes.xz`), language icons (`Languages.xz`), native `.car` app icon compilation (`icon.py`), and light/dark base palettes |

## Requirements

- macOS 15+ (Apple Silicon)
- Xcode Command Line Tools (`clang`, `actool`, `iconutil`, `codesign`)
- [Silk](https://github.com/silk-lang/silk) compiler (`silk` on `PATH` or `~/.silk/bin/silk`)
- Python 3 (for resource packaging and E2E tests)

## Build & Run

```bash
# Build FullSilk.app, bin/fullsilk, and sign ad-hoc
make build

# Launch the app
open FullSilk.app

# Or open a Markdown document directly
open -a ./FullSilk.app examples/Playground.md
```

## Testing

```bash
# Run Silk unit tests (13 suites) + live app CLI/IPC/MCP end-to-end tests
make test

# Run only Silk unit tests
make test-silk
```

## CLI & MCP Usage

Enable **CLI / MCP Access** in **Settings → General** (`Read Only` or `Read & Edit`), then use `bin/fullsilk`:

```bash
./bin/fullsilk --version
./bin/fullsilk list
./bin/fullsilk read
./bin/fullsilk themes
./bin/fullsilk theme-preview --base Dark
./bin/fullsilk mcp          # Read-only MCP stdio server (4 tools)
./bin/fullsilk mcp --edit   # Read & edit MCP stdio server (11 tools)
```

## License

Icons are derived from Material Icon Theme (MIT License; see `resources/icons/LICENSE-Material.txt`).
