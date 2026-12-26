import Darwin
import Foundation

/// Facts about one running process, read straight from the kernel.
///
/// `ProcessTree` shells out to `ps`, which is fine for a click. Hooks run on
/// the agent's time, so this must not spawn anything.
struct LiveProcess: Equatable {
    let pid: pid_t
    let parent: pid_t
    /// With the pid, identifies a process for good: pids get reused.
    let startedAt: Double
    let hasTerminal: Bool

    init?(pid: pid_t) {
        guard pid > 0 else { return nil }
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var query: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&query, UInt32(query.count), &info, &size, nil, 0) == 0, size > 0,
              info.kp_proc.p_pid == pid, Int32(info.kp_proc.p_stat) != SZOMB else { return nil }
        self.pid = pid
        parent = info.kp_eproc.e_ppid
        let start = info.kp_proc.p_starttime
        startedAt = Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000
        hasTerminal = info.kp_eproc.e_tdev != -1
    }

    var name: String { path.isEmpty ? "" : URL(fileURLWithPath: path).lastPathComponent }

    var path: String {
        var buffer = [CChar](repeating: 0, count: 4096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return "" }
        return String(decoding: buffer.prefix(Int(length)).map(UInt8.init(bitPattern:)), as: UTF8.self)
    }

    /// The agent that ran a hook: the nearest ancestor that is not a shell.
    static func agent(above pid: pid_t) -> LiveProcess? {
        let shells: Set = ["sh", "bash", "zsh", "dash", "fish", "env"]
        var current = LiveProcess(pid: pid)
        for _ in 0..<8 {
            guard let process = current, process.pid > 1 else { return nil }
            if !shells.contains(process.name) { return process }
            current = LiveProcess(pid: process.parent)
        }
        return nil
    }

    /// Whether `pid` was started by `ancestor`, directly or a few steps removed.
    static func isDescendant(_ pid: pid_t, of ancestor: pid_t) -> Bool {
        var current = LiveProcess(pid: pid)
        for _ in 0..<4 {
            guard let process = current, process.parent > 1 else { return false }
            if process.parent == ancestor { return true }
            current = LiveProcess(pid: process.parent)
        }
        return false
    }

    static func isRunning(named name: String) -> Bool {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        return pids.prefix(Int(max(0, count))).contains { LiveProcess(pid: $0)?.name == name }
    }
}
