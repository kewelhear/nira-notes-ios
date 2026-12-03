import PDFKit
import UIKit

@MainActor
final class ThumbnailGenerator {
    static let shared = ThumbnailGenerator()

    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 80
    }

    func invalidate(documentID: UUID) {
        cache.removeObject(forKey: documentID.uuidString as NSString)
    }

    func pdfThumbnail(for documentID: UUID, pdfURL: URL, targetSize: CGSize) async -> UIImage? {
        let key = documentID.uuidString as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }

        let image: UIImage? = await Task.detached(priority: .utility) {
            guard let pdfDocument = PDFDocument(url: pdfURL),
                  let firstPage = pdfDocument.page(at: 0) else {
                return nil
            }
            let renderSize = CGSize(
                width: max(targetSize.width * 2.0, 240),
                height: max(targetSize.height * 2.0, 320)
            )
            return firstPage.thumbnail(of: renderSize, for: .mediaBox)
        }.value

        if let image {
            cache.setObject(image, forKey: key)
        }
        return image
    }
}
