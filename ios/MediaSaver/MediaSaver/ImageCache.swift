import SwiftUI
import UIKit

/// URLをキーにした画像・データのメモリキャッシュ。
/// グリッド・ビューア・保存で共用し、同じ画像の再ダウンロードを防ぐ。
enum ImageCache {
    private static let images: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.totalCostLimit = 64 * 1024 * 1024
        cache.countLimit = 60
        return cache
    }()
    private static let datas: NSCache<NSURL, NSData> = {
        let cache = NSCache<NSURL, NSData>()
        cache.totalCostLimit = 32 * 1024 * 1024
        cache.countLimit = 40
        return cache
    }()

    static func cachedImage(for url: URL) -> UIImage? {
        images.object(forKey: url as NSURL)
    }

    /// 画像を返す。キャッシュに無ければダウンロードして両方のキャッシュに入れる。
    static func loadImage(_ url: URL) async throws -> UIImage {
        if let hit = cachedImage(for: url) {
            return hit
        }
        let data = try await loadData(url)
        guard let image = UIImage(data: data) else {
            throw URLError(.cannotDecodeContentData)
        }
        images.setObject(image, forKey: url as NSURL, cost: data.count)
        return image
    }

    /// 生データを返す（保存用）。一度取得したURLは再ダウンロードしない。
    static func loadData(_ url: URL) async throws -> Data {
        if let hit = datas.object(forKey: url as NSURL) {
            return hit as Data
        }
        let (data, _) = try await URLSession.shared.data(from: url)
        datas.setObject(data as NSData, forKey: url as NSURL, cost: data.count)
        return data
    }
}

/// キャッシュ経由で画像を表示するビュー（グリッドやアバター用）。
/// 読み込み中は同じ大きさの下地を置き、画像はフェードインするのでレイアウトは跳ねない。
struct CachedImage: View {
    var url: URL?
    var placeholderSystemImage = "photo"
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            Theme.placeholder
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                Image(systemName: failed ? "exclamationmark.circle" : placeholderSystemImage)
                    .font(.body)
                    .foregroundStyle(.tertiary)
            }
        }
        .clipped()
        .animation(Theme.spring, value: image != nil)
        .task(id: url) {
            failed = false
            guard let url else {
                image = nil
                failed = true
                return
            }
            if let hit = ImageCache.cachedImage(for: url) {
                image = hit
                return
            }
            image = nil
            do {
                let loaded = try await ImageCache.loadImage(url)
                guard !Task.isCancelled else { return }
                image = loaded
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
        }
    }
}
