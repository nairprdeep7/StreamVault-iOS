import SwiftUI
import UIKit

/// High-performance cached async image view backed by ImageCacheManager (NSCache + disk).
/// Eliminates flicker, repeated fetches, and main-thread decoding jank during fast scrolling.
public struct CachedAsyncImage<Placeholder: View>: View {
    private let url: URL?
    private let contentMode: ContentMode
    private let placeholder: () -> Placeholder

    @State private var loadedImage: UIImage?
    @State private var isLoading: Bool = false

    public init(
        url: URL?,
        contentMode: ContentMode = .fill,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.url = url
        self.contentMode = contentMode
        self.placeholder = placeholder
    }

    public var body: some View {
        Group {
            if let loadedImage {
                Image(uiImage: loadedImage)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .transition(.opacity.animation(.easeInOut(duration: 0.18)))
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            guard let url else {
                loadedImage = nil
                return
            }
            isLoading = true
            let image = await ImageCacheManager.shared.image(for: url)
            if !Task.isCancelled {
                loadedImage = image
                isLoading = false
            }
        }
    }
}
