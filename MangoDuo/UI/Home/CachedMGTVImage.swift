import SwiftUI
import UIKit

/// Fast in-memory cached image loader that sends `Referer: https://www.mgtv.com/`
/// so Mango TV CDN posters always load crisply without referrer blocks.
public final class MGTVImageCache {
    public static let shared = MGTVImageCache()
    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 240
        c.totalCostLimit = 80 * 1024 * 1024
        return c
    }()

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = URLCache(memoryCapacity: 40 * 1024 * 1024, diskCapacity: 150 * 1024 * 1024)
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.timeoutIntervalForRequest = 10
        return URLSession(configuration: cfg)
    }()

    public func image(for urlString: String) -> UIImage? {
        cache.object(forKey: urlString as NSString)
    }

    public func load(urlString: String) async -> UIImage? {
        guard !urlString.isEmpty, let url = URL(string: urlString) else { return nil }
        if let hit = cache.object(forKey: urlString as NSString) {
            return hit
        }
        var req = URLRequest(url: url)
        req.setValue("https://www.mgtv.com/", forHTTPHeaderField: "Referer")
        req.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        do {
            let (data, response) = try await session.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return nil
            }
            guard let img = UIImage(data: data) else { return nil }
            cache.setObject(img, forKey: urlString as NSString, cost: data.count)
            return img
        } catch {
            return nil
        }
    }
}

public struct CachedMGTVImage<Placeholder: View>: View {
    public let urlString: String
    @ViewBuilder public let placeholder: () -> Placeholder

    @State private var loadedImage: UIImage? = nil

    public init(urlString: String, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.urlString = urlString
        self.placeholder = placeholder
        _loadedImage = State(initialValue: MGTVImageCache.shared.image(for: urlString))
    }

    public var body: some View {
        Group {
            if let img = loadedImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder()
            }
        }
        .task(id: urlString) {
            if let cached = MGTVImageCache.shared.image(for: urlString) {
                loadedImage = cached
                return
            }
            loadedImage = await MGTVImageCache.shared.load(urlString: urlString)
        }
    }
}
