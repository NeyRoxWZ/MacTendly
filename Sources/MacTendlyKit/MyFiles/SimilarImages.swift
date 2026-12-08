import Foundation
import ImageIO
import Vision

/// Groupe d'images visuellement proches. Proches ne veut pas dire interchangeables :
/// rien n'est présélectionné, on conseille seulement laquelle garder.
public struct SimilarGroup: Identifiable, Hashable, Sendable {
    public var id: String { images.map(\.path).sorted().joined(separator: "|") }
    public let images: [FileEntry]
    /// Image conseillée : la plus grande résolution, puis la plus lourde.
    public let recommended: String
}

/// Recherche d'images similaires avec Vision (empreintes visuelles), en local et en lecture seule.
public struct SimilarImages: Sendable {
    public static let extensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "webp", "gif", "bmp"]
    /// Distance maximale entre deux empreintes pour les dire similaires (plus petit = plus strict).
    public let threshold: Float
    /// Garde-fou de durée : au-delà, les images les plus lourdes sont traitées en priorité.
    public let maxImages: Int

    public init(threshold: Float = 0.35, maxImages: Int = 4000) {
        self.threshold = threshold
        self.maxImages = maxImages
    }

    public func find(in root: String, progress: @Sendable (Int, Int) -> Void = { _, _ in },
                     isCancelled: @Sendable () -> Bool = { Task.isCancelled }) -> [SimilarGroup] {
        let images = MyFilesScanner().files(in: root, minSize: MyFilesScanner.duplicateThreshold, isCancelled: isCancelled)
            .filter { Self.extensions.contains(($0.path as NSString).pathExtension.lowercased()) }
            .sorted { $0.size > $1.size }
            .prefix(maxImages)
        var prints: [(FileEntry, VNFeaturePrintObservation, Int)] = []
        for (i, image) in images.enumerated() {
            if isCancelled() { return [] }
            if i % 20 == 0 { progress(i, images.count) }
            autoreleasepool {
                if let fp = Self.featurePrint(image.path) { prints.append((image, fp, Self.pixelCount(image.path))) }
            }
        }
        return groups(of: prints.map { $0.1 }, isCancelled: isCancelled).map { idx in
            let members = idx.map { prints[$0] }
            let best = members.max { ($0.2, $0.0.size) < ($1.2, $1.0.size) }!
            return SimilarGroup(images: members.map(\.0).sorted { $0.path < $1.path }, recommended: best.0.path)
        }.sorted { $0.images.count > $1.images.count }
    }

    func groups(of prints: [VNFeaturePrintObservation], isCancelled: () -> Bool) -> [[Int]] {
        // Regroupement par union-find sur les paires proches.
        var parent = Array(prints.indices)
        func leader(_ i: Int) -> Int { var i = i; while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }; return i }
        for i in prints.indices {
            if i % 50 == 0 && isCancelled() { return [] }
            for j in (i + 1)..<prints.count {
                var d: Float = .infinity
                guard (try? prints[i].computeDistance(&d, to: prints[j])) != nil, d <= threshold else { continue }
                parent[leader(j)] = leader(i)
            }
        }
        return Dictionary(grouping: prints.indices, by: leader).values.filter { $0.count > 1 }
    }

    static func featurePrint(_ path: String) -> VNFeaturePrintObservation? {
        let request = VNGenerateImageFeaturePrintRequest()
        let handler = VNImageRequestHandler(url: URL(fileURLWithPath: path), options: [:])
        guard (try? handler.perform([request])) != nil else { return nil }
        return request.results?.first
    }

    static func pixelCount(_ path: String) -> Int {
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return 0 }
        return (props[kCGImagePropertyPixelWidth] as? Int ?? 0) * (props[kCGImagePropertyPixelHeight] as? Int ?? 0)
    }
}
