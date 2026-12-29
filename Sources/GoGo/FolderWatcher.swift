import CoreServices
import Foundation

/// Observa pastas e tudo dentro delas via FSEvents, e chama o handler na main queue.
/// Funciona por caminho, então continua valendo se a pasta for apagada e recriada.
final class FolderWatcher {
    private final class Box {
        let handler: () -> Void
        init(_ handler: @escaping () -> Void) { self.handler = handler }
    }

    private let stream: FSEventStreamRef
    private let box: Box

    init?(urls: [URL], latency: TimeInterval, handler: @escaping () -> Void) {
        let box = Box(handler)
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(box).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<Box>.fromOpaque(info).takeUnretainedValue().handler()
        }
        guard let stream = FSEventStreamCreate(nil, callback, &context, urls.map(\.path) as CFArray,
                                               FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                                               latency, FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone))
        else { return nil }
        self.stream = stream
        self.box = box
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }

    deinit {
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
