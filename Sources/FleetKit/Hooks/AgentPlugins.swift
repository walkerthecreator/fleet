import Foundation

/// Source for the plugins fleet installs into agents that take code rather
/// than shell hooks. Both send the same small message to the same receiver.
///
/// Neither may ever throw, print or make the agent wait: a status light is not
/// worth interrupting anyone's work for.
enum AgentPlugins {
    /// Proves a file is ours before it is overwritten or deleted.
    static let marker = "Installed by fleet"

    /// Delivers messages one at a time, so they arrive in the order they
    /// happened. `SHIM` and `AGENT` are filled in per agent.
    private static func sender(shim: String, agent: AgentSession.Provider) -> String {
        """
        import { spawn } from "node:child_process";

        const SHIM = \(literal(shim));
        let queue = Promise.resolve();

        function deliver(message) {
          return new Promise((resolve) => {
            try {
              const child = spawn(SHIM, ["\(agent.rawValue)"], { stdio: ["pipe", "ignore", "ignore"] });
              child.on("error", resolve);
              child.on("close", resolve);
              child.stdin.on("error", () => {});
              child.stdin.end(JSON.stringify({ ...message, pid: process.pid }));
            } catch {
              resolve();
            }
          });
        }

        function send(message) {
          queue = queue.then(() => deliver(message));
          return queue;
        }
        """
    }

    static func openCode(shim: String) -> String {
        """
        // \(marker). Tells the menu bar when a session is working or needs you.
        // Remove it from fleet's gear menu, or delete this file.
        \(sender(shim: shim, agent: .opencode))

        export const FleetPlugin = async ({ directory }) => {
          const parents = new Map(); // subagent session -> the session it works for
          const titles = new Map();
          const pending = new Map(); // session -> ids of unanswered prompts
          const busy = new Set();

          const rootOf = (id) => {
            const seen = new Set();
            while (parents.has(id) && !seen.has(id)) {
              seen.add(id);
              id = parents.get(id);
            }
            return id;
          };

          const report = (id) => {
            const prompts = pending.get(id);
            const waiting = prompts && [...prompts.values()][0];
            send({
              event: waiting ? "waiting" : busy.has(id) ? "working" : "idle",
              detail: waiting || undefined,
              session: id,
              cwd: directory,
              title: titles.get(id),
            });
          };

          const answered = (id, request) => {
            const prompts = pending.get(id);
            if (!prompts) return;
            if (request) prompts.delete(request);
            else prompts.clear();
            if (prompts.size === 0) pending.delete(id);
          };

          return {
            event: async ({ event }) => {
              try {
                const p = event.properties ?? {};
                switch (event.type) {
                  case "session.created":
                  case "session.updated": {
                    const info = p.info;
                    if (info.parentID) {
                      parents.set(info.id, info.parentID);
                      return;
                    }
                    // Until OpenCode names a session it carries a timestamp.
                    if (!info.title || info.title.startsWith("New session")) return;
                    if (titles.get(info.id) === info.title) return;
                    titles.set(info.id, info.title);
                    send({ event: "renamed", session: info.id, title: info.title });
                    return;
                  }
                  case "session.status": {
                    const id = p.sessionID;
                    if (p.status.type === "idle") {
                      // A finished subagent does not mean the session is done.
                      if (parents.has(id)) return;
                      busy.delete(id);
                      answered(id);
                    } else {
                      busy.add(rootOf(id));
                    }
                    report(rootOf(id));
                    return;
                  }
                  case "permission.asked":
                  case "question.asked": {
                    const id = rootOf(p.sessionID);
                    const why = event.type === "question.asked" ? "question" : "permission prompt";
                    if (!pending.has(id)) pending.set(id, new Map());
                    pending.get(id).set(p.id, why);
                    report(id);
                    return;
                  }
                  case "permission.replied":
                  case "question.replied":
                  case "question.rejected": {
                    const id = rootOf(p.sessionID);
                    answered(id, p.requestID);
                    report(id);
                    return;
                  }
                  case "session.deleted":
                    if (!parents.has(p.info.id)) send({ event: "ended", session: p.info.id });
                    return;
                }
              } catch {}
            },
          };
        };

        """
    }

    static func pi(shim: String) -> String {
        """
        // \(marker). Tells the menu bar when a session is working or needs you.
        // Remove it from fleet's gear menu, or delete this file.
        \(sender(shim: shim, agent: .pi))

        export default function (pi) {
          const report = (event, ctx, extra = {}) => {
            try {
              return send({
                event,
                session: ctx.sessionManager.getSessionId(),
                cwd: ctx.cwd,
                title: pi.getSessionName(),
                ...extra,
              });
            } catch {}
          };
          // Handlers are awaited by Pi, so none of them returns the delivery
          // except the last: the process exits right after that one.
          pi.on("session_start", (_event, ctx) => void report("started", ctx));
          pi.on("session_info_changed", (_event, ctx) => void report("renamed", ctx));
          pi.on("before_agent_start", (event, ctx) => void report("working", ctx, { prompt: event.prompt }));
          pi.on("agent_start", (_event, ctx) => void report("working", ctx));
          pi.on("agent_settled", (_event, ctx) => void report("idle", ctx));
          pi.on("ui_prompt_start", (event, ctx) => void report("waiting", ctx, { detail: event.title || "question" }));
          pi.on("ui_prompt_end", (_event, ctx) => void report(ctx.isIdle() ? "idle" : "working", ctx));
          pi.on("session_shutdown", async (_event, ctx) => {
            await report("ended", ctx);
          });
        }

        """
    }

    /// A JavaScript string literal. JSON strings are a subset of those.
    private static func literal(_ value: String) -> String {
        guard let data = try? JSONEncoder().encode(value) else { return "\"\"" }
        return String(decoding: data, as: UTF8.self)
    }
}
