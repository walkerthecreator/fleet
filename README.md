# fleet

A macOS menu bar app that shows every AI coding agent running on this machine,
and — more importantly — tells you when one has stopped and is **waiting on you**.

Status: early. Claude Code support first, Codex to follow.

## Build

```sh
./Scripts/bundle.sh      # → build/fleet.app
open ./build/fleet.app
```

Requires Swift 6+ and macOS 14+.

## How it works

Claude Code exposes an official machine-readable listing:

```sh
claude agents --json
```

`fleet` calls that on change (triggered by filesystem events on
`~/.claude/sessions/`) and renders the result. No private file formats are
parsed, so upstream changes are far less likely to break it.
