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

Icons are [Lucide](https://lucide.dev), drawn as vector paths — no font, no
asset catalog, no image files. `Sources/FleetKit/Icons/SVGPath.swift` parses SVG
path data at runtime, so adding an icon means pasting the elements out of its
`.svg` into `LucideIcon.swift`.

Each agent state gets a distinct *shape* rather than just a distinct colour, so
rows stay readable in monochrome and for colour-blind users:

| State | Icon |
|---|---|
| waiting on you | `circle-alert`, amber |
| working | `loader-circle` |
| idle | `circle` |
| unknown | `circle-dashed` |

```sh
.build/release/Fleet --icons sheet.png   # contact sheet at real render sizes
```

Vector path parsing compiles and runs happily while drawing something subtly
wrong — a mirrored arc, an inverted sweep. That flag renders every icon at the
sizes the app actually uses, because looking at the pixels is the only real
check.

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
swift test                     # 20 tests, incl. a live check against the CLI
.build/release/Fleet --print   # dump what the collectors see, then exit
```

`--print` runs the exact production code path from a terminal, which is more
useful than squinting at the menu bar.

## Status

Claude Code support is complete. Codex is next — see
[docs/codex-notes.md](docs/codex-notes.md) for why it is harder (no `--json`;
the viable source is read-only SQLite).
