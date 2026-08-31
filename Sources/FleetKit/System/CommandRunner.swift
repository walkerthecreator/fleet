import Foundation

public struct CommandOutput: Sendable {
    public let stdout: Data
    public let stderr: String
    public let exitCode: Int32
}

public enum CommandFailure: Error, Equatable, Sendable {
    case executableNotFound(String)
    case launchFailed(String)
    case timedOut(after: TimeInterval)
    case nonZeroExit(code: Int32, stderr: String)
}

/// Minimal `Process` wrapper with a timeout and deadlock-free pipe draining.
public enum CommandRunner {

    public static func run(
        executable: URL,
        arguments: [String],
        timeout: TimeInterval = 10
    ) async throws -> CommandOutput {
        try await Task.detached(priority: .utility) {
            try runSync(executable: executable, arguments: arguments, timeout: timeout)
        }.value
    }

    static func runSync(
        executable: URL,
        arguments: [String],
        timeout: TimeInterval
    ) throws -> CommandOutput {
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw CommandFailure.executableNotFound(executable.path)
        }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let outPipe = Pipe(), errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            throw CommandFailure.launchFailed(error.localizedDescription)
        }

        // Drain both pipes concurrently. Reading one to EOF before the other can
        // deadlock: the child blocks writing to the pipe we are not reading.
        let out = Box(Data()), err = Box(Data())
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "sh.fleet.command", attributes: .concurrent)
        for (handle, box) in [(outPipe.fileHandleForReading, out),
                              (errPipe.fileHandleForReading, err)] {
            group.enter()
            queue.async {
                box.set(handle.readDataToEndOfFile())
                group.leave()
            }
        }

        if group.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            _ = group.wait(timeout: .now() + 2)
            process.waitUntilExit()
            throw CommandFailure.timedOut(after: timeout)
        }
        process.waitUntilExit()

        return CommandOutput(
            stdout: out.get(),
            stderr: String(data: err.get(), encoding: .utf8) ?? "",
            exitCode: process.terminationStatus
        )
    }
}

/// Lock-guarded value, so the pipe-draining closures can hand results back
/// without tripping strict concurrency checking.
private final class Box<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T
    init(_ value: T) { self.value = value }
    func set(_ newValue: T) { lock.lock(); value = newValue; lock.unlock() }
    func get() -> T { lock.lock(); defer { lock.unlock() }; return value }
}
