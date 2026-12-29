import AppKit
import SwiftUI

actor ThumbnailStore {
    static let shared = ThumbnailStore()
    private var cache: [String: Data] = [:]
    func thumbnail(_ recipe: Recipe, executable: URL) -> Data? {
        guard !Task.isCancelled else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let encoded = try? encoder.encode(recipe) else { return nil }
        let key = executable.path + encoded.base64EncodedString()
        if let data = cache[key] { return data }
        guard let output = try? Editor.runCLI(recipe, executable: executable, temp: FileManager.default.temporaryDirectory, image: nil, size: 96) else { return nil }
        defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
        guard let data = try? Data(contentsOf: output.appendingPathComponent("basecolor.png")) else { return nil }
        if cache.count >= 100 { cache.removeAll() }
        cache[key] = data
        return data
    }
}

@MainActor
final class ThumbnailLoader: ObservableObject {
    @Published var image: NSImage?
    func load(_ recipe: Recipe, executable: URL) async {
        if let data = await ThumbnailStore.shared.thumbnail(recipe, executable: executable), !Task.isCancelled {
            image = NSImage(data: data)
        }
    }
}

struct MaterialSwatch: View {
    var recipe: Recipe
    var executable: URL
    var size: CGFloat = 42
    @StateObject private var loader = ThumbnailLoader()
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: NSColor(hex: recipe.isHairCard ? "#BCC9CC" : recipe.color)))
            if let image = loader.image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.black.opacity(0.15), lineWidth: 1) }
        .task(id: recipe.name) { await loader.load(recipe, executable: executable) }
        .accessibilityHidden(true)
    }
}
