# fleet

A macOS menu bar app that shows every AI coding agent running on your Mac, and
tells you when one has stopped and is **waiting on you**.

[Website](https://fleet.nitinjaswal.space) ·
[Latest release](https://github.com/walkerthecreator/fleet/releases/latest) ·
[Report a bug](https://github.com/walkerthecreator/fleet/issues/new/choose)

![The fleet menu in light and dark: two agents that need you at the top, each with an Open button, then the ones that are working or idle](docs/menu.webp)

The hard part is not knowing how many agents are running. It is noticing that
one has been sitting on a permission prompt for ten minutes while you were
looking somewhere else.

- **One count in the menu bar,** with an orange dot when an agent needs you.
- **Whatever needs you is at the top,** and one click takes you to it.
- **Nothing leaves your Mac.** No account, no server and no open port.

## Install

```sh
curl -fsSL https://fleet.nitinjaswal.space/install.sh | sh
```

That downloads the latest release, checks it, puts it in `/Applications` and
opens it. Look for the stack icon in your menu bar. It needs macOS 14 or later.
You can [read the script](site/public/install.sh) first.

To start fleet when you log in, turn on **Launch at Login** in its gear menu.

fleet is an early version, so a few things to know:

- It is not notarized by Apple. The line above works, but a zip downloaded in a
  browser will be blocked by macOS.
- It does not update itself. Run the same line again to get the latest version.
- It is built for Intel Macs too, but has not been tried on one yet.

To build it yourself instead, see [CONTRIBUTING.md](CONTRIBUTING.md).

## What it works with

| Agent | Setup |
|---|---|
| Claude Code | none |
| Anything running in Herdr or T3 Code | none |
| Codex, Antigravity, OpenCode, Pi | turn it on under **Connected Agents** in the gear menu |

[Other agents](#other-agents) says what turning one on changes, and what fleet
cannot see yet.

## Uninstall

1. In the gear menu, turn off **Launch at Login** and everything under
   **Connected Agents**. That takes fleet's hooks back out of your agents'
   settings.
2. Choose **Quit fleet** in the same menu.
3. Delete the app and its folder:

```sh
rm -rf /Applications/fleet.app ~/.fleet
```

If your account cannot write to `/Applications`, the app is in `~/Applications`
instead. If you connected Codex or Antigravity and already had a hooks file,
fleet's copy of the original is still next to it as `hooks.json.before-fleet`.
You can delete that too.

Deleted the app before step 1? Install it again, turn those off, then delete it.
Until you do, keep `~/.fleet`: the hooks left in your agents call a script in it,
which does nothing once the app is gone.

## Reading the menu

Each row shows the icon of the app its agent runs in, and each state has its own
*shape* on the right as well as its own section, so nothing relies on colour:

| State | On the right |
|---|---|
| waiting on you | an Open button, with the reason in orange |
| working | a spinner |
| idle, or unknown | its age |
| waiting over a week | its age, inside the folded section |

The panel shows in light or dark to match your Mac. Refresh (⌘R), Settings (⌘,)
and Quit (⌘Q) are behind the gear.

A session that has waited on you for over a week moves to a section of its own at
the bottom, folded shut, and is no longer counted. A number that never goes down
stops being looked at. What matters is when it last did something, not when it
started, so an old session that gets stuck today still counts.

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
| Herdr | the exact terminal, via Herdr's own CLI |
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
/Applications/fleet.app/Contents/MacOS/fleet hooks                     # what is connected
/Applications/fleet.app/Contents/MacOS/fleet hooks connect codex       # or antigravity, opencode, pi
/Applications/fleet.app/Contents/MacOS/fleet hooks disconnect codex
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

## Contributing

Bug reports and pull requests are welcome.
[CONTRIBUTING.md](CONTRIBUTING.md) covers building, testing and adding an agent.

## License

[MIT](LICENSE). The icon sets it draws from keep their own licenses, listed in
[docs/THIRD-PARTY.md](docs/THIRD-PARTY.md). The app icons on the landing page
and in the picture above belong to their own projects.
