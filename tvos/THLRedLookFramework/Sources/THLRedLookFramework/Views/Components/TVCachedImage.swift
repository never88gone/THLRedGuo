import SwiftUI
import Kingfisher

public struct TVCachedImage<Placeholder: View>: View {
    private let urlString: String?
    private let contentMode: SwiftUI.ContentMode
    private let fadeDuration: TimeInterval
    private let downsamplingSize: CGSize?
    private let cache: ImageCache
    private let placeholder: () -> Placeholder

    public init(
        urlString: String?,
        contentMode: SwiftUI.ContentMode = .fill,
        fadeDuration: TimeInterval = 0.2,
        downsamplingSize: CGSize? = nil,
        cache: ImageCache = .default,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        TVImageCacheService.shared.configureIfNeeded()
        self.urlString = urlString
        self.contentMode = contentMode
        self.fadeDuration = fadeDuration
        self.downsamplingSize = downsamplingSize
        self.cache = cache
        self.placeholder = placeholder
    }

    public init(
        url: URL?,
        contentMode: SwiftUI.ContentMode = .fill,
        fadeDuration: TimeInterval = 0.2,
        downsamplingSize: CGSize? = nil,
        cache: ImageCache = .default,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.init(
            urlString: url?.absoluteString,
            contentMode: contentMode,
            fadeDuration: fadeDuration,
            downsamplingSize: downsamplingSize,
            cache: cache,
            placeholder: placeholder
        )
    }

    public var body: some View {
        if let url = TVImageCacheService.shared.normalizeURL(urlString) {
            imageBody(for: url)
        } else {
            placeholder()
        }
    }

    @ViewBuilder
    private func imageBody(for url: URL) -> some View {
        let base = KFImage(url)
            .targetCache(cache)
            .backgroundDecode()
            .placeholder { placeholder() }
            .onFailureView { placeholder() }

        let sampled = applyDownsampling(to: base)
        let faded = applyFade(to: sampled)
        faded
            .resizable()
            .aspectRatio(contentMode: contentMode)
    }

    private func applyDownsampling(to image: KFImage) -> KFImage {
        guard let downsamplingSize,
              downsamplingSize.width > 0,
              downsamplingSize.height > 0 else {
            return image
        }
        return image.downsampling(size: downsamplingSize)
    }

    private func applyFade(to image: KFImage) -> KFImage {
        guard fadeDuration > 0 else { return image }
        return image.fade(duration: fadeDuration)
    }
}

public struct TVAvatarCachedImage<Placeholder: View>: View {
    private let urlString: String?
    private let size: CGFloat
    private let fadeDuration: TimeInterval
    private let cache: ImageCache
    private let placeholder: () -> Placeholder

    public init(
        urlString: String?,
        size: CGFloat,
        fadeDuration: TimeInterval = 0.15,
        cache: ImageCache = .default,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.urlString = urlString
        self.size = size
        self.fadeDuration = fadeDuration
        self.cache = cache
        self.placeholder = placeholder
    }

    public var body: some View {
        let targetSide = max(64, size * 2)
        TVCachedImage(
            urlString: urlString,
            contentMode: .fill,
            fadeDuration: fadeDuration,
            downsamplingSize: CGSize(width: targetSide, height: targetSide),
            cache: cache,
            placeholder: placeholder
        )
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}
