import SwiftUI
import VisionKit

/// The document camera of iOS: finds the edges, straightens the page and takes the picture by itself.
struct Scanner: UIViewControllerRepresentable {
    /// Every page as a JPEG; empty when cancelled.
    let done: ([Data]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        private let done: ([Data]) -> Void
        init(done: @escaping ([Data]) -> Void) { self.done = done }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            // One page after the other: twenty pictures at once would not fit into memory.
            let pages = (0..<scan.pageCount).compactMap { index in
                autoreleasepool { scan.imageOfPage(at: index).jpegData(compressionQuality: 0.7) }
            }
            done(pages)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { done([]) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: any Error) { done([]) }
    }
}

/// Puts the pages into one PDF. The pictures stay JPEGs in it, so a page has a few hundred kilobytes.
nonisolated enum PDFMaker {
    /// Width of A4 in points; the height follows the page.
    private static let width: CGFloat = 595

    @concurrent static func document(from pages: [Data]) async throws -> Data {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: width, height: 842)).pdfData { context in
            for page in pages {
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
