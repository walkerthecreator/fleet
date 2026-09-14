import Darwin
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

        let completion = DispatchGroup()
        let exited = DispatchGroup()
        completion.enter()
        exited.enter()
        process.terminationHandler = { _ in
            exited.leave()
            completion.leave()
        }

        do {
            try process.run()
        } catch {
            throw CommandFailure.launchFailed(error.localizedDescription)
        }

        let deadline = DispatchTime.now() + timeout
        // DispatchIO drains both streams without blocking a thread on EOF. Its
        // reads can be stopped even if a descendant keeps a pipe open.
        let out = Box(Data()), err = Box(Data())
        let readError = Box<Int32?>(nil)
        let queue = DispatchQueue(label: "sh.fleet.command")
        var readers: [DispatchIO] = []
        defer { readers.forEach { $0.close(flags: .stop) } }
        for (handle, box) in [(outPipe.fileHandleForReading, out),
                              (errPipe.fileHandleForReading, err)] {
            let reader = DispatchIO(type: .stream, fileDescriptor: handle.fileDescriptor,
                                    queue: queue) { _ in
                try? handle.close()
            }
            readers.append(reader)
            completion.enter()
            reader.read(offset: 0, length: Int.max, queue: queue) { done, data, error in
                if let data { box.update { $0.append(contentsOf: data) } }
                if error != 0 { readError.update { if $0 == nil { $0 = error } } }
                if done { completion.leave() }
            }
        }

        if completion.wait(timeout: deadline) == .timedOut {
            if process.isRunning {
                process.terminate()
                if exited.wait(timeout: .now() + 2) == .timedOut, process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                }
            }
            // Foundation reaps the child asynchronously. Never wait without a
            // deadline, including after SIGKILL or when only pipes remain open.
            throw CommandFailure.timedOut(after: timeout)
        }
        if let error = readError.get() {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(error))
        }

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
    func update(_ body: (inout T) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        body(&value)
    }
    func get() -> T { lock.lock(); defer { lock.unlock() }; return value }
}
