#if os(macOS)
    import Foundation
    import Darwin

    /// Watch the local database only while the Mac field view is alive.
    /// A second process can commit a cloud receipt while this window is open.
    final class JournalWatcher {
        private var sources = [DispatchSourceFileSystemObject]()
        private var delayed: DispatchWorkItem?

        init(directory: URL, changed: @escaping @MainActor () -> Void) {
            for path in ["triptrack.sqlite-wal", "triptrack.sqlite"] {
                let fd = open(directory.appendingPathComponent(path).path, O_EVTONLY | O_NOFOLLOW)
                guard fd >= 0 else { continue }
                let source = DispatchSource.makeFileSystemObjectSource(
                    fileDescriptor: fd, eventMask: [.write, .extend], queue: .main)
                source.setEventHandler { [weak self] in
                    guard let self else { return }
                    self.delayed?.cancel()
                    let event = DispatchWorkItem { Task { @MainActor in changed() } }
                    self.delayed = event
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: event)
                }
                source.setCancelHandler { close(fd) }
                sources.append(source)
                source.resume()
            }
        }
        deinit {
            delayed?.cancel()
            for source in sources { source.cancel() }
        }
    }
#endif
