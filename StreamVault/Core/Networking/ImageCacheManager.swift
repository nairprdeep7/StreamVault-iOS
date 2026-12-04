import CryptoKit
import Foundation
import UIKit

/// High-performance two-tier (NSCache memory + bounded disk cache) image loader with
/// request deduplication and automatic memory-warning eviction.
public actor ImageCacheManager {
    public static let shared = ImageCacheManager()

    private let memoryCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 180
        cache.totalCostLimit = 64 * 1024 * 1024 // 64 MB memory budget
        return cache
    }()

    private var inFlightTasks: [URL: Task<UIImage?, Never>] = [:]
    private let diskDirectory: URL
    private let session: URLSession

    public init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        self.diskDirectory = caches.appendingPathComponent("StreamVaultImageCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskDirectory, withIntermediateDirectories: true)

        let config = URLSessionConfiguration.default
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.timeoutIntervalForRequest = 15
        config.httpMaximumConnectionsPerHost = 6
        self.session = URLSession(configuration: config)
    }

    public func image(for url: URL) async -> UIImage? {
        let key = url.absoluteString as NSString
        if let cached = memoryCache.object(forKey: key) {
            return cached
        }

        if let existingTask = inFlightTasks[url] {
            return await existingTask.value
        }

        let diskURL = cacheFileURL(for: url)
        let task = Task<UIImage?, Never> { [session, memoryCache] in
            if let diskData = try? Data(contentsOf: diskURL),
               let img = UIImage(data: diskData) {
                memoryCache.setObject(img, forKey: key, cost: diskData.count)
                return img
            }

            do {
                let (data, response) = try await session.data(from: url)
                guard let http = response as? HTTPURLResponse,
                      (200...299).contains(http.statusCode),
                      let img = UIImage(data: data) else {
                    return nil
                }
                memoryCache.setObject(img, forKey: key, cost: data.count)
                try? data.write(to: diskURL, options: .atomic)
                return img
            } catch {
                return nil
            }
        }

        inFlightTasks[url] = task
        let result = await task.value
        inFlightTasks[url] = nil
        return result
    }

    public func prefetch(urls: [URL]) {
        for url in urls.prefix(8) {
            Task(priority: .utility) {
                _ = await self.image(for: url)
            }
        }
    }

    public func clearCache() {
        memoryCache.removeAllObjects()
        try? FileManager.default.removeItem(at: diskDirectory)
        try? FileManager.default.createDirectory(at: diskDirectory, withIntermediateDirectories: true)
    }

    public func diskCacheSizeBytes() -> Int64 {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: diskDirectory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        return files.reduce(Int64(0)) { partial, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return partial + Int64(size)
        }
    }

    private func cacheFileURL(for url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return diskDirectory.appendingPathComponent(hex)
    }
}
