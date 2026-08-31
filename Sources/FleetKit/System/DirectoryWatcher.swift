import Foundation

/// Fires when a directory's contents change.
///
/// Used as a cheap "something happened" trigger, not as a data source: the
/// authoritative answer still comes from the CLI. This is what lets the app feel
/// instant without polling a subprocess in a tight loop.
public final class DirectoryWatcher: @unchecked Sendable {

    private let descriptor: Int32
    private let source: DispatchSourceFileSystemObject

    public init?(url: URL, queue: DispatchQueue = .main, onChange: @escaping @Sendable () -> Void) {
        descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }

        source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .delete, .rename, .attrib],
            queue: queue
        )
        source.setEventHandler(handler: onChange)
        let fd = descriptor
        source.setCancelHandler { close(fd) }
        source.resume()
    }

    deinit { source.cancel() }
}
