# fleet

A macOS menu bar app that shows every AI coding agent running on this machine —
and, more to the point, tells you when one has stopped and is **waiting on you**.

The problem it solves is not "how many agents are running". It is noticing, at a
glance, that a session has been sitting on a permission prompt for ten minutes
while you were looking somewhere else.

```
▲2                             ← menu bar: two sessions need you

┌────────────────────────────────────────────┐
│  fleet                    2 waiting · 1 working │
├────────────────────────────────────────────┤
│  ▲  checkout-total-error              12h  │
│     ~/projects/api · permission prompt     │
│  ▲  Move old settings page to a new…   5d  │
│     ~/projects/me/web-app · blocked · bg   │
│  ◐  docs-search-update                25m  │
│     ~/projects/me · busy                   │
│  ○  ui-61                             13h  │
│     ~/projects/ui · idle                   │
└────────────────────────────────────────────┘
```

Sessions that need a human always sort to the top, and the menu bar count shows
those in preference to the busy ones.

## Install

```sh
./Scripts/install.sh     # → /Applications/fleet.app, and launches it
```

Or build without installing:

```sh
./Scripts/bundle.sh && open ./build/fleet.app
```

Launch-at-login is a checkbox in the dropdown, but macOS only registers a login
item for an app in `/Applications` — so use `install.sh` if you want it.

Requires macOS 14+ and Swift 6.

## Icons

Icons are drawn as vector paths — no font, no asset catalog, no image files.
`Sources/FleetKit/Icons/SVGPath.swift` parses SVG path data at runtime, so
adding one means pasting the elements out of its `.svg` into `Glyph.swift`.

Because the parser takes arbitrary path data, sets mix freely: most glyphs are
[Lucide](https://lucide.dev) (stroked), and the spinner is
[Remix Icon](https://remixicon.com)'s `loader-3` (filled). `Glyph.renderMode`
carries that difference.

Each agent state gets a distinct *shape* as well as a colour, so rows stay
readable in monochrome and for colour-blind users:

| State | Icon | Colour |
|---|---|---|
| waiting on you | `circle-alert` + tinted row | amber |
| working | `loader-3`, spinning | accent |
| idle | `circle-check` | green |
| unknown | `circle-dashed` | dim |

## Clicking a session

Clicking a row jumps to wherever that agent actually is.

`fleet` resolves the session's pid to its controlling terminal (`/dev/ttysNNN`)
and walks up the process tree to the owning `.app` — a Claude session's ancestry
runs `claude → zsh → login → iTermServer → iTerm2`. No hardcoded list of
terminals is needed to *identify* the app; only to focus a tab within one.

| Terminal | Result |
|---|---|
| iTerm2, Terminal.app | the exact tab, matched on `tty` |
| VS Code and others | the app is brought forward |
| background sessions | no terminal exists, so the cwd is revealed in Finder |

Right-click any row for "Reveal in Finder" and "Copy Path".

Focusing a tab uses Apple Events, so macOS asks for Automation permission the
first time. Note that the grant is tied to the app's code signature — rebuilding
with an ad-hoc signature can make macOS ask again.

```sh
.build/release/Fleet --where   # what clicking each session would do
```

## Seeing it without opening the menu

```sh
.build/release/Fleet --preview out.png   # the whole dropdown, with sample data
.build/release/Fleet --icons sheet.png     # every glyph, at real render sizes
```

`--preview` renders the dropdown headlessly via `ImageRenderer`, so layout work
does not need someone to open the menu and describe what they see. `--icons`
does the same for the glyph set: vector path parsing compiles and runs happily
while drawing something subtly wrong — a mirrored arc, an inverted sweep — and
looking at the pixels is the only real check.

Note that `ImageRenderer` cannot draw AppKit-backed controls, which is one
reason the footer's checkbox is a glyph rather than a system `Toggle`.

## How it works

Claude Code ships an official machine-readable listing:

```sh
claude agents --json
```

`fleet` calls that and renders the result. No private file formats are parsed, so
upstream changes are far less likely to break it. The CLI already filters dead
sessions and merges interactive and background ones into a single list.

Refreshes are triggered by filesystem events on `~/.claude/sessions/` rather than
by polling, with a slow timer as a safety net — so the app is idle at 0% CPU
between actual changes.

If a refresh fails, the last good list stays on screen with the error shown
beside it. An empty menu should mean "nothing is running", never "the lookup
broke".

## Verifying

```sh
swift test                     # existing suite; live CLI check skipped by default
FLEET_LIVE_CLI_TESTS=1 swift test --filter LiveCLIIntegrationTests
.build/release/Fleet --print   # dump what the collectors see, then exit
```

`--print` runs the exact production code path from a terminal, which is more
useful than squinting at the menu bar.

The opt-in live check is skipped when Claude is unavailable. An empty session
list is valid; CLI failures and unexpected output still fail the check.

## Site

The landing page lives in [`site/`](site) — Vite, plain TypeScript, no
framework. `cd site && pnpm install && pnpm dev`. The dropdown in its hero is
drawn in HTML from the same states and sort order as the app rather than
screenshotted, so it never goes stale against a redesign.

## Status

Claude Code support is complete. Codex is next — see
[docs/codex-notes.md](docs/codex-notes.md) for why it is harder (no `--json`;
the viable source is read-only SQLite).
