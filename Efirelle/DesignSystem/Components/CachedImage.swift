import SwiftUI
import UIKit

/// Картинки по адресу без мелькания: уже загруженная показывается сразу (кэш в памяти),
/// новая проявляется плавно поверх подложки. `key` — что изображено (например, эфир):
/// пока грузится свежий кадр, на месте остаётся прошлый кадр того же эфира, а не пустая карточка.
struct CachedImage: View {
    let url: URL?
    var key: String?
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?

    init(url: URL?, key: String? = nil, contentMode: ContentMode = .fill) {
        self.url = url
        self.key = key
        self.contentMode = contentMode
        _image = State(initialValue: ImageMemoryCache.shared.image(url: url, key: key))
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            }
        }
        .task(id: url) { await load() }
    }

    private func load() async {
        guard let url else { return }
        if let cached = ImageMemoryCache.shared.image(url: url, key: nil) {
            if image !== cached { image = cached }
            return
        }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let loaded = UIImage(data: data) else { return }
        // Раскодировать заранее, чтобы первый показ не притормаживал прокрутку.
        let prepared = await loaded.byPreparingForDisplay() ?? loaded
        guard !Task.isCancelled else { return }
        ImageMemoryCache.shared.store(prepared, url: url, key: key)
        withAnimation(.easeOut(duration: 0.25)) { image = prepared }
    }
}

/// Загруженные картинки на время работы приложения: по адресу и последняя картинка для каждого `key`.
@MainActor
final class ImageMemoryCache {
    static let shared = ImageMemoryCache()

    private let byURL: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 300
        return cache
    }()
    private let byKey: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 200
        return cache
    }()

    /// Картинка этого адреса, а если её ещё нет — последняя картинка того же `key`.
    func image(url: URL?, key: String?) -> UIImage? {
        if let url, let image = byURL.object(forKey: url as NSURL) { return image }
        if let key { return byKey.object(forKey: key as NSString) }
        return nil
    }

    func store(_ image: UIImage, url: URL, key: String?) {
        byURL.setObject(image, forKey: url as NSURL)
        if let key { byKey.setObject(image, forKey: key as NSString) }
    }
}

/// Последние кадры эфиров, которые только что смотрели: карточка в ленте показывает такой кадр,
/// а не обложку с сервера (она может отставать на минуту-две). Кадр старше минуты уже не нужен —
/// к этому времени обновится и обложка.
@MainActor
@Observable
final class LiveFrames {
    static let shared = LiveFrames()

    private static let lifetime: TimeInterval = 60
    private var frames: [String: (image: UIImage, date: Date)] = [:]

    func frame(for id: String) -> UIImage? {
        guard let entry = frames[id], Date.now.timeIntervalSince(entry.date) < Self.lifetime else { return nil }
        return entry.image
    }

    func store(_ image: UIImage, for id: String) {
        frames = frames.filter { Date.now.timeIntervalSince($0.value.date) < Self.lifetime }
        frames[id] = (image, .now)
    }
}
