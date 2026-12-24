import UIKit

/// Puts the pages into one PDF. The pictures stay JPEGs in it, so a page has less than a megabyte.
nonisolated enum PDFMaker {
    /// Width of A4 in points; the height follows the page.
    private static let width: CGFloat = 595

    @concurrent static func document(from pages: [Data]) async throws -> Data {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: width, height: 842)).pdfData { context in
            for page in pages {
                // One page after the other: twenty pictures at once would not fit into memory.
                autoreleasepool {
                    guard let image = UIImage(data: page), image.size.width > 0 else { return }
                    let bounds = CGRect(x: 0, y: 0, width: width, height: width * image.size.height / image.size.width)
                    context.beginPage(withBounds: bounds, pageInfo: [:])
                    image.draw(in: bounds)
                }
            }
        }
        return data
    }
}
