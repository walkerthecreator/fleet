# Codex research notes (for the phase 4 collector)

> **Superseded, December 2026.** Codex now has lifecycle hooks, including
> `PermissionRequest`, so "waiting on you" *is* expressible and fleet uses those
> instead of the databases below. See "Other agents" in the README. Kept for
> what it records about Codex's local storage.

Findings from a read-only survey of `~/.codex` on this machine. Codex is
materially harder than Claude Code, which is why it was deferred out of v1.

## There is no official machine-readable listing

`codex agents` — *"Browse all agent sessions on the shared local app-server
daemon"* — is an **interactive TUI picker only**. No `--json`, no non-interactive
flag. So unlike `claude agents --json`, there is nothing scriptable to call.

The app-server processes expose **no listening TCP port**; their protocol is
stdio/pipe-based (`thread/resume`, `thread/fork`, `turn/start` method literals
appear in the binary). No `thread/list`-style bulk-listing method was found.

## One process hosts many threads

Confirmed: a single `codex … app-server` process holds **multiple**
`~/.codex/thread-writer-locks/<uuid>.lock` files open simultaneously. There are
also two independent app-servers running (ChatGPT.app and the VS Code extension)
that converge on the same `~/.codex` store.

**Process scanning alone is therefore insufficient** — the thread registry is
required.

## Best data source: read-only SQLite

Open with `file:...?mode=ro` — never write.

- **`~/.codex/state_5.sqlite`**, table `threads` — the roster. Useful columns:
  `id`, `cwd`, `source` (`"vscode"`, `"cli"`, or a JSON object like
  `{"subagent":{...}}`), `model`, `archived`, `updated_at`, `preview`,
  `first_user_message`.
- **`~/.codex/thread_history_1.sqlite`**, table `thread_turns` — the busy signal.
  `status='inProgress' AND completed_at IS NULL` means **busy right now**
  (verified stable across repeated polls). Terminal values: `completed`,
  `failed`, `interrupted`.

Gotcha: `~/.codex/sqlite/` holds a **stale June 2026 copy** of several of these
databases. The live ones are the top-level `~/.codex/*.sqlite`. Do not glob both.

## Titles

Do **not** use `threads.title` — it was observed containing an entire
multi-paragraph first user message rather than a label. Prefer
`~/.codex/session_index.jsonl` (`{"id", "thread_name", "updated_at"}`, an append
log — last entry for an id wins), falling back to `threads.preview`.

## Mapping to our model

Codex has no distinct "waiting on you" state — idle and abandoned look
identical (both are simply absent from the busy set). So `.waiting` is likely
**not** expressible for Codex, and its sessions will be `.working` or `.idle`
only. That asymmetry is exactly why `AgentSession` keeps `nativeStatus`.

Caveat worth defending against: a stale `inProgress` row may survive an
app-server crash. Cross-check against a currently-held writer lock (via `lsof`)
before trusting it.
