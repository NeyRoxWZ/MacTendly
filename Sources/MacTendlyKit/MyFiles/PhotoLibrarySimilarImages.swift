import AppKit
import Foundation
import ImageIO
import Photos
import Vision

/// Comparaison locale en lecture seule. Les identifiants Photos ne sont jamais traités comme des chemins.
public struct PhotoLibrarySimilarImages: Sendable {
    public struct Photo: Identifiable, Sendable {
        public let id: String
        public let width: Int
        public let height: Int
        public let date: Date?
    }

    public struct Group: Identifiable, Sendable {
        public var id: String { recommended }
        public let photos: [Photo]
        public let recommended: String
    }

    public struct Result: Sendable {
        public let groups: [Group]
        public let scanned: Int
        public let unavailable: Int
        public let total: Int
    }

    public static let scanLimit = 4000

    public init() {}

    public static var authorized: Bool { canRead(PHPhotoLibrary.authorizationStatus(for: .readWrite)) }

    public static func authorize() async -> Bool {
        canRead(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
    }

    private static func canRead(_ status: PHAuthorizationStatus) -> Bool {
        status == .authorized || status == .limited
    }

    public func scan(progress: (Int, Int) -> Void) -> Result? {
        guard Self.authorized else { return nil }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let assets = PHAsset.fetchAssets(with: .image, options: options)
        let count = min(assets.count, Self.scanLimit)
        return compare(total: assets.count, limit: count, progress: progress) { index in
            let asset = assets.object(at: index)
            let photo = Photo(id: asset.localIdentifier, width: asset.pixelWidth, height: asset.pixelHeight,
                              date: asset.creationDate)
            return (photo, Self.image(for: asset, side: 320))
        }
    }

    public static func thumbnail(id: String) -> CGImage? {
        guard authorized, let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        return image(for: asset, side: 720)
    }

    private static func image(for asset: PHAsset, side: CGFloat) -> CGImage? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.isNetworkAccessAllowed = false
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        var image: CGImage?
        PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side),
                                              contentMode: .aspectFit, options: options) { result, _ in
            image = result?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        return image
    }

    func compare(total: Int, limit: Int, progress: (Int, Int) -> Void,
                 photoAt: (Int) -> (Photo, CGImage?)) -> Result? {
        var photos: [Photo] = []
        var prints: [VNFeaturePrintObservation] = []
        for i in 0..<limit {
            if Task.isCancelled { return nil }
            if i % 20 == 0 { progress(i, limit) }
            autoreleasepool {
                let (photo, image) = photoAt(i)
                guard let image else { return }
                let request = VNGenerateImageFeaturePrintRequest()
                let handler = VNImageRequestHandler(cgImage: image, options: [:])
                guard (try? handler.perform([request])) != nil, let print = request.results?.first else { return }
                photos.append(photo)
                prints.append(print)
            }
        }
        progress(limit, limit)
        let similar = SimilarImages().groups(of: prints) { Task.isCancelled }
        guard !Task.isCancelled else { return nil }
        let groups = similar.compactMap { indices -> Group? in
            let group = indices.map { photos[$0] }
            guard let best = group.max(by: { ($0.width * $0.height, $0.id) < ($1.width * $1.height, $1.id) }) else { return nil }
            return Group(photos: group, recommended: best.id)
        }.sorted { ($0.photos.count, $0.id) > ($1.photos.count, $1.id) }
        return Result(groups: groups, scanned: photos.count, unavailable: limit - photos.count, total: total)
    }
}
