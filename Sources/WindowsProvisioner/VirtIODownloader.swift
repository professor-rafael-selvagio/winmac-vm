import Foundation

public enum VirtIODownloaderError: Error, LocalizedError, Sendable {
    case httpError(statusCode: Int)
    case downloadFailed(String)
    case fileMoveFailed(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .httpError(let statusCode):
            return "Erro HTTP \(statusCode) ao baixar a imagem VirtIO."
        case .downloadFailed(let message):
            return "Falha ao baixar virtio-win.iso: \(message)"
        case .fileMoveFailed(let message):
            return "Falha ao salvar virtio-win.iso no destino: \(message)"
        case .cancelled:
            return "Download da imagem VirtIO cancelado."
        }
    }
}

public final class VirtIODownloader: @unchecked Sendable {
    public static let stableISOURL = URL(
        string: "https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/stable-virtio/virtio-win.iso"
    )!

    private static let minimumValidISOSizeBytes: Int64 = 1_000_000

    public init() {}

    public static func defaultDestinationURL() -> URL {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)

        return appSupport
            .appendingPathComponent("WindowsForMac", isDirectory: true)
            .appendingPathComponent("downloads", isDirectory: true)
            .appendingPathComponent("virtio-win.iso", isDirectory: false)
    }

    public static func existingDownloadedISOPath() -> String? {
        let url = defaultDestinationURL()
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path) else {
            return nil
        }

        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              let size = (attributes[.size] as? NSNumber)?.int64Value,
              size > minimumValidISOSizeBytes else {
            return nil
        }

        return url.path
    }

    public func download(
        to destinationURL: URL = VirtIODownloader.defaultDestinationURL(),
        onProgress: @escaping @Sendable (Double, Int64, Int64) -> Void
    ) async throws -> URL {
        let delegate = DownloadSessionDelegate(
            destinationURL: destinationURL,
            onProgress: onProgress
        )
        let session = URLSession(
            configuration: .default,
            delegate: delegate,
            delegateQueue: nil
        )
        let task = session.downloadTask(with: Self.stableISOURL)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                delegate.start(task: task, session: session, continuation: continuation)
            }
        } onCancel: {
            delegate.cancel()
        }
    }
}

private final class DownloadSessionDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destinationURL: URL
    private let onProgress: @Sendable (Double, Int64, Int64) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, Error>?
    private var task: URLSessionDownloadTask?
    private var session: URLSession?
    private var isFinished = false
    private var isCancelled = false

    init(
        destinationURL: URL,
        onProgress: @escaping @Sendable (Double, Int64, Int64) -> Void
    ) {
        self.destinationURL = destinationURL
        self.onProgress = onProgress
        super.init()
    }

    func start(
        task: URLSessionDownloadTask,
        session: URLSession,
        continuation: CheckedContinuation<URL, Error>
    ) {
        lock.lock()
        self.task = task
        self.session = session
        self.continuation = continuation
        let alreadyCancelled = isCancelled
        lock.unlock()

        if alreadyCancelled {
            task.cancel()
            finish(with: .failure(VirtIODownloaderError.cancelled))
            return
        }

        task.resume()
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let currentTask = task
        lock.unlock()

        currentTask?.cancel()
        finish(with: .failure(VirtIODownloaderError.cancelled))
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let fraction: Double
        if totalBytesExpectedToWrite > 0 {
            fraction = min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        } else {
            fraction = 0.0
        }
        onProgress(fraction, totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let httpResponse = downloadTask.response as? HTTPURLResponse,
           !(200..<300).contains(httpResponse.statusCode) {
            finish(with: .failure(VirtIODownloaderError.httpError(statusCode: httpResponse.statusCode)))
            return
        }

        let fileManager = FileManager.default
        let parentDir = destinationURL.deletingLastPathComponent()

        do {
            try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)

            let stagedURL = parentDir.appendingPathComponent(".virtio-win-\(UUID().uuidString).tmp")
            defer {
                if fileManager.fileExists(atPath: stagedURL.path) {
                    try? fileManager.removeItem(at: stagedURL)
                }
            }

            try fileManager.moveItem(at: location, to: stagedURL)

            if fileManager.fileExists(atPath: destinationURL.path) {
                _ = try fileManager.replaceItemAt(destinationURL, withItemAt: stagedURL)
            } else {
                try fileManager.moveItem(at: stagedURL, to: destinationURL)
            }

            let finalSize = (try? fileManager.attributesOfItem(atPath: destinationURL.path)[.size] as? NSNumber)?.int64Value ?? 0
            onProgress(1.0, finalSize, finalSize)
            finish(with: .success(destinationURL))
        } catch {
            finish(with: .failure(VirtIODownloaderError.fileMoveFailed(error.localizedDescription)))
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        if let error {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                finish(with: .failure(VirtIODownloaderError.cancelled))
            } else {
                finish(with: .failure(VirtIODownloaderError.downloadFailed(error.localizedDescription)))
            }
        } else {
            finish(with: .failure(VirtIODownloaderError.downloadFailed("Download finalizado sem arquivo temporário.")))
        }
    }

    private func finish(with result: Result<URL, Error>) {
        lock.lock()
        guard !isFinished else {
            lock.unlock()
            return
        }
        isFinished = true
        let cont = continuation
        continuation = nil
        let activeSession = session
        session = nil
        task = nil
        lock.unlock()

        activeSession?.finishTasksAndInvalidate()
        cont?.resume(with: result)
    }
}
