import AppKit
import CoreServices
import Darwin
import Foundation

// MARK: - Thread-Safe State Box for FSEvents + kqueue Callbacks

private final class WatcherSharedState {
    private let lock = NSLock()
    let resolvedRootPath: String
    let watchSubtree: Bool
    let debounceInterval: TimeInterval
    private var onChange: (() -> Void)?
    private var onRootDeleted: (() -> Void)?
    private var debounceWorkItem: DispatchWorkItem?
    private var stopped = false

    init(
        resolvedRootPath: String,
        watchSubtree: Bool,
        debounceInterval: TimeInterval,
        onRootDeleted: (() -> Void)?,
        onChange: @escaping () -> Void
    ) {
        self.resolvedRootPath = resolvedRootPath
        self.watchSubtree = watchSubtree
        self.debounceInterval = debounceInterval
        self.onRootDeleted = onRootDeleted
        self.onChange = onChange
    }

    var isStopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    func markStopped() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if stopped { return false }
        stopped = true
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        onChange = nil
        onRootDeleted = nil
        return true
    }

    func schedule(rootGone: Bool = false) {
        lock.lock()
        guard !stopped else {
            lock.unlock()
            return
        }
        debounceWorkItem?.cancel()
        let rootPath = resolvedRootPath
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let active = !self.stopped
            let changeHandler = self.onChange
            let deletedHandler = self.onRootDeleted
            self.lock.unlock()

            guard active else { return }
            if rootGone, !FileManager.default.fileExists(atPath: rootPath) {
                deletedHandler?()
            } else {
                changeHandler?()
            }
        }
        debounceWorkItem = work
        let delay = debounceInterval
        lock.unlock()

        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}

// MARK: - Native Real-Time Directory Watcher (kqueue + macOS FSEvents)

final class DirectoryWatcher {
    private let state: WatcherSharedState
    private let resourceLock = NSLock()
    private var fileDescriptor: Int32 = -1
    private var dispatchSource: DispatchSourceFileSystemObject?
    private var eventStream: FSEventStreamRef?
    private static let watcherQueue = DispatchQueue(label: "io.winmacexplorer.dirwatcher", qos: .utility)

    init(
        url: URL,
        watchSubtree: Bool = false,
        debounceInterval: TimeInterval = 0.12,
        onRootDeleted: (() -> Void)? = nil,
        onChange: @escaping () -> Void
    ) {
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL.path
        self.state = WatcherSharedState(
            resolvedRootPath: resolved,
            watchSubtree: watchSubtree,
            debounceInterval: debounceInterval,
            onRootDeleted: onRootDeleted,
            onChange: onChange
        )
        startKqueueWatcher()
        startFSEventStream()
    }

    deinit {
        stop()
    }

    func stop() {
        guard state.markStopped() else { return }

        resourceLock.lock()
        let source = dispatchSource
        dispatchSource = nil
        let fd = fileDescriptor
        fileDescriptor = -1
        let stream = eventStream
        eventStream = nil
        resourceLock.unlock()

        if let source {
            source.cancel()
        } else if fd >= 0 {
            close(fd)
        }

        if let stream {
            Self.watcherQueue.async {
                FSEventStreamStop(stream)
                FSEventStreamInvalidate(stream)
                FSEventStreamRelease(stream)
            }
        }
    }

    private func startKqueueWatcher() {
        let fd = open(state.resolvedRootPath, O_EVTONLY)
        guard fd >= 0 else { return }

        let mask: DispatchSource.FileSystemEvent = [.write, .extend, .attrib, .link, .rename, .delete, .revoke]
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: mask, queue: Self.watcherQueue)
        let sharedState = self.state

        source.setEventHandler { [weak source] in
            guard !sharedState.isStopped else { return }
            let flags = source?.data ?? []
            let rootDeletedOrMoved = flags.contains(.delete) || flags.contains(.rename) || flags.contains(.revoke)
            sharedState.schedule(rootGone: rootDeletedOrMoved)
        }

        source.setCancelHandler {
            close(fd)
        }

        resourceLock.lock()
        self.fileDescriptor = fd
        self.dispatchSource = source
        resourceLock.unlock()

        source.resume()
    }

    private func startFSEventStream() {
        let pathsToWatch = [state.resolvedRootPath] as CFArray
        let retainedState = Unmanaged.passRetained(state)

        var context = FSEventStreamContext(
            version: 0,
            info: retainedState.toOpaque(),
            retain: nil,
            release: { infoPtr in
                guard let infoPtr else { return }
                Unmanaged<WatcherSharedState>.fromOpaque(infoPtr).release()
            },
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, clientCallBackInfo, numEvents, eventPathsPtr, eventFlagsPtr, _ in
            guard let info = clientCallBackInfo else { return }
            let sharedState = Unmanaged<WatcherSharedState>.fromOpaque(info).takeUnretainedValue()
            guard !sharedState.isStopped else { return }

            let rootPath = sharedState.resolvedRootPath
            let rootPrefix = rootPath.hasSuffix("/") ? rootPath : (rootPath + "/")

            let cfArr = Unmanaged<CFArray>.fromOpaque(eventPathsPtr).takeUnretainedValue()
            guard let cfPaths = cfArr as? [String] else {
                sharedState.schedule()
                return
            }

            var relevant = false
            var rootAffected = false

            for i in 0..<min(numEvents, cfPaths.count) {
                let changedPath = URL(fileURLWithPath: cfPaths[i]).resolvingSymlinksInPath().standardizedFileURL.path
                let flags = eventFlagsPtr[i]

                if (flags & UInt32(kFSEventStreamEventFlagRootChanged)) != 0 {
                    rootAffected = true
                    relevant = true
                    break
                }

                if sharedState.watchSubtree {
                    if changedPath == rootPath || changedPath.hasPrefix(rootPrefix) {
                        relevant = true
                        break
                    }
                } else {
                    let parentPath = (changedPath as NSString).deletingLastPathComponent
                    if changedPath == rootPath || parentPath == rootPath {
                        relevant = true
                        break
                    }
                }
            }

            if relevant {
                sharedState.schedule(rootGone: rootAffected)
            }
        }

        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes |
            kFSEventStreamCreateFlagFileEvents |
            kFSEventStreamCreateFlagNoDefer |
            kFSEventStreamCreateFlagWatchRoot
        )

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            pathsToWatch,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.10,
            flags
        ) else {
            retainedState.release()
            return
        }

        resourceLock.lock()
        self.eventStream = stream
        resourceLock.unlock()

        FSEventStreamSetDispatchQueue(stream, Self.watcherQueue)
        FSEventStreamStart(stream)
    }
}
