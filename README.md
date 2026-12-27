# fleet

A macOS menu bar app that shows every AI coding agent running on this machine —
and, more to the point, tells you when one has stopped and is **waiting on you**.

The problem it solves is not "how many agents are running". It is noticing, at a
glance, that a session has been sitting on a permission prompt for ten minutes
while you were looking somewhere else.

```
▤• 4                       ← menu bar: four agents, and one or more needs you

┌──────────────────────────────────────────┐
│  4 Agents                            (⚙) │
│  2 need you, 1 working                   │
│                                          │
│  Needs you                             2 │
│ ╭──────────────────────────────────────╮ │
│ │ ▣  checkout-total-error       (Open) │ │
│ │    Permission prompt · Claude Code   │ │
│ │ ▣  Move old settings page…    (Open) │ │
│ │    Blocked · Claude Code             │ │
│ ╰──────────────────────────────────────╯ │
│  Working                               1 │
│ ╭──────────────────────────────────────╮ │
│ │ ▣  docs-search-update              ◌ │ │
│ │    Codex in T3 Code · me             │ │
│ ╰──────────────────────────────────────╯ │
│  Idle                                  1 │
│ ╭──────────────────────────────────────╮ │
│ │ ▣  ui-61                       13h › │ │
│ │    Antigravity in Terminal · ui      │ │
│ ╰──────────────────────────────────────╯ │
│ ╭──────────────────────────────────────╮ │
│ │ Waiting over a week              3 › │ │
│ ╰──────────────────────────────────────╯ │
└──────────────────────────────────────────┘
```

The menu bar shows how many agents are running, with an orange dot when one of
them needs you. Those always sort to the top. The menu bar item and the header
are derived from the same `FleetSummary`, so they can never disagree. The panel
follows Apple's grouped-list style, in light and dark; `Palette` in `Theme.swift`
holds its colours. Refresh (⌘R), Settings (⌘,) and Quit (⌘Q) are behind the gear.

A session that has waited on you for over a week moves to a section of its own at
the bottom, folded shut, and leaves both counts. A number that never goes down stops being
looked at. What matters is when it last did something, not when it started, so
an old session that gets stuck today still counts.

## Install

```sh
curl -fsSL https://fleet.nitinjaswal.space/install.sh | sh
```

That downloads the latest release, checks it, and puts it in `/Applications`.
Or build it from a clone, which needs Swift 6:

```sh
./Scripts/install.sh     # → /Applications/fleet.app, and launches it
```

Or build without installing:

```sh
./Scripts/bundle.sh && open ./build/fleet.app
```

Launch-at-login lives behind the gear in the dropdown, but macOS only registers a login
item for an app in `/Applications` — so use `install.sh` if you want it.

Requires macOS 14+.

`./Scripts/package.sh` makes the two files a release needs, `fleet.zip` and its
checksum. The installer is `site/public/install.sh`.

## Icons

Icons are drawn as vector paths — no font, no asset catalog, no image files.
`Sources/FleetKit/Icons/SVGPath.swift` parses SVG path data at runtime, so
adding one means pasting the elements out of its `.svg` into `Glyph.swift`.

Most glyphs are [Lucide](https://lucide.dev), and sets mix freely because the
parser takes arbitrary path data. `Glyph.renderMode` says whether one is stroked
or filled.

The menu bar item is drawn into an `NSImage`. It has to be: a `MenuBarExtra`
label keeps only text and images, and silently drops SwiftUI shapes.

Each row shows the icon of the app its agent runs in, and each state has its own
*shape* on the right as well as its own section, so nothing relies on colour:

| State | On the right |
|---|---|
| waiting on you | an Open button, with the reason in orange |
| working | a spinner |
| idle, or unknown | its age |
| waiting over a week | its age, inside the folded section |

## Clicking a session

Clicking a row goes wherever that agent actually is, as far as the app it runs
in allows.

`fleet` resolves the session's pid to its controlling terminal (`/dev/ttysNNN`)
and walks up the process tree to the owning `.app` — a Claude session's ancestry
runs `claude → zsh → login → iTermServer → iTerm2`. No hardcoded list of
terminals is needed to *identify* the app; only to go further within one.

| Where it runs | Result |
|---|---|
| iTerm2, Terminal.app | the exact tab, matched on `tty` |
| Zed | the window with that project, via Zed's own CLI |
| background sessions | the terminal already attached to it, or a new one running `claude attach <id>` |
| Warp, Ghostty, VS Code | the app is brought forward |

Warp and Ghostty expose no way for another app to pick a tab, so bringing them
forward is as far as it goes. VS Code matches windows on the exact folder, so
asking it to open a session started in a subfolder would make a new window
rather than find the right one; it is left at activation on purpose.

A background session has no window of its own, so there is nothing to jump
to until one is attached. If a `claude attach` for it is already running
somewhere, clicking goes to that terminal. Otherwise fleet opens a new window
in the terminal your Mac runs shell scripts with (Terminal unless you changed
it), titled after the agent, and types `claude attach <id>` into it — iTerm2
and Terminal are scripted directly; anything else gets a self-deleting
`.command` script. Hovering a background row shows "Attach" in place of its
age. Right-click it for "Copy Attach Command" to paste into a terminal of your
choice instead.

Right-click any row for "Reveal in Finder" and "Copy Path".

Focusing a tab uses Apple Events, so macOS asks for Automation permission the
first time. Note that the grant is tied to the app's code signature — rebuilding
with an ad-hoc signature can make macOS ask again.

```sh
.build/release/Fleet --where   # what clicking each session would do
```

## Seeing it without opening the menu

```sh
.build/release/Fleet --preview out.png   # every dropdown state, light and dark
.build/release/Fleet --icons sheet.png     # every glyph, at real render sizes
.build/release/Fleet --snapshot now.png    # your own sessions, in a real window
```

`--preview` renders the dropdown headlessly via `ImageRenderer`, so layout work
does not need someone to open the menu and describe what they see. It draws
every state side by side — the everyday list, a failed refresh over a stale
list, empty, unavailable and loading — in light and dark, because the states
nobody opens the menu to see are the ones that quietly rot. `--icons`
does the same for the glyph set: vector path parsing compiles and runs happily
while drawing something subtly wrong — a mirrored arc, an inverted sweep — and
looking at the pixels is the only real check.

Note that `ImageRenderer` cannot draw AppKit-backed controls, so the panel
contains none: the gear opens a real `NSMenu` from a plain button rather than
using SwiftUI's `Menu`, which the renderer drew as a placeholder.

## How it works

Claude Code ships an official machine-readable listing:

```sh
claude agents --json
```

`fleet` calls that and renders the result. It avoids private formats, with one
exception (T3 Code, below), so upstream changes are less likely to break it. The CLI already filters dead
sessions and merges interactive and background ones into a single list.

Refreshes are triggered by filesystem events on `~/.claude/sessions/` rather than
by polling, with a slow timer as a safety net. Herdr and T3 Code announce
nothing, so those two are asked every 5 seconds, which takes a few milliseconds.

If a refresh fails, the last good list stays on screen with the error shown
beside it. An empty menu should mean "nothing is running", never "the lookup
broke".

### Other agents

Claude Code needs no setup. Codex, Antigravity, OpenCode and Pi have no such
listing, so they report to fleet instead. Turn each one on under **Connected
Agents** in the gear menu, or from a terminal:

```sh
.build/release/Fleet hooks                     # what is connected
.build/release/Fleet hooks connect codex       # or antigravity, opencode, pi
.build/release/Fleet hooks disconnect codex
```

| Agent | What connecting changes | Afterwards |
|---|---|---|
| Codex | adds entries to `~/.codex/hooks.json` | run `/hooks` in Codex and trust them |
| Antigravity | adds a `fleet` entry to `~/.gemini/config/hooks.json` | restart it |
| OpenCode | adds `~/.config/opencode/plugins/fleet.js` | restart it |
| Pi | adds `~/.pi/agent/extensions/fleet.ts` | restart it |

Every hook runs the same script, `~/.fleet/bin/fleet-hook`, which passes the
event to `fleet hook <agent>`. That writes one small file per session to
`~/.fleet/sessions/`, which the app watches. There is no server and no open
port, and events still land while fleet is closed.

- **It cannot get in an agent's way.** The script always succeeds and prints
  nothing an agent acts on, even after fleet has been deleted.
- **It keeps very little:** folder, state, process id and a title. If a session
  has no name, the title is the first line of the first prompt, cut to 60
  characters. Nothing leaves the machine.
- **It leaves your config alone.** Other hooks are preserved, invalid JSON is
  never touched, and an existing file is copied to `hooks.json.before-fleet`
  before the first change.

Known gaps:

- Antigravity has no event for its own approval prompts. Questions show as
  waiting, but a session stuck on an approval shows as working, unless it runs
  in Herdr and tells Herdr.
- Codex reports a prompt but not your answer, so an approved command shows as
  waiting until it finishes.
- Pi has no built-in approvals. It shows as waiting only when an extension asks
  something.

### Herdr and T3 Code

Neither needs any setup, and both can run agents fleet has no hook for.

- **Herdr:** read from `herdr-core ls --json`. Never started if it is not running.
- **T3 Code:** read from its database, `~/.t3/userdata/statev2.sqlite`, opened
  read-only and without touching messages. Its CLI can only list one project at
  a time. This is the one private format fleet reads, so a T3 update can break
  it; the menu then says so. A finished thread stays listed for an hour, after
  which it is history rather than a running agent.

An agent seen from several sides is one row. Rows are matched by process or by
session id, never by folder or title: two agents in one folder are two agents.

To add another agent, give it a case in `AgentSession.Provider`, a parser in
`HookEvent` (none is needed if its plugin sends fleet's own message format) and
a file to install in `HookConnector`.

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

Claude Code, Codex, Antigravity, OpenCode and Pi are supported, and so is
anything running inside Herdr or T3 Code.

## License

[MIT](LICENSE). The icon sets it draws from keep their own licenses, listed in
[docs/THIRD-PARTY.md](docs/THIRD-PARTY.md), and the Herdr and T3 Code icons on
the landing page belong to those projects.
