import AblagoCore
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import Vision

/// Turns photos into pages: picks the sharpest, cuts out the page and evens out the light. One job after the other, so
/// that an older iPhone does not run out of memory.
actor PageWorkshop {
    nonisolated struct Choice: Sendable {
        let photo: Data
        /// nil: no page found, the whole photo counts.
        let corners: PageCorners?
        let problem: PageCheck.Problem?
    }

    nonisolated struct Pages: Sendable {
        /// Cut out, but with the light as it was.
        let plain: Data
        /// With even light. nil when that did not help reading.
        let bright: Data?
    }

    static let shared = PageWorkshop()

    /// Long side of a finished page: 300 dpi would be 3508 on A4, more than a phone really resolves.
    private static let longSide: CGFloat = 3000
    private static let quality = 0.75
    private static let colours = CGColorSpace(name: CGColorSpace.sRGB)!
    /// Calculates with sRGB values as they are, because `PageLight` measures them that way too.
    private let context = CIContext(options: [
        .workingColorSpace: colours, .workingFormat: NSNumber(value: CIFormat.RGBAh.rawValue), .cacheIntermediates: false,
    ])

    /// The sharpest of the photos, and whether it is good enough. `expected`: where the page lay just before.
    func choose(from photos: [Data], expected: PageCorners? = nil) -> Choice? {
        // All of them show the same page, so what was found in one helps with the others.
        var found: [PageCorners?] = []
        for photo in photos {
            autoreleasepool { found.append(Self.upright(photo).flatMap { PageFinder.corners(VNImageRequestHandler(ciImage: $0)) }) }
        }
        var best: (choice: Choice, sharpness: Double)?
        for (index, photo) in photos.enumerated() {
            autoreleasepool {
                guard let image = Self.upright(photo) else { return }
                var suggestions = [found[index]].compactMap { $0 } + found.compactMap { $0 } + [expected].compactMap { $0 }
                suggestions += PageFinder.rectangles(VNImageRequestHandler(ciImage: image))
                let corners = self.grey(image, longSide: 800).flatMap { small in
                    let whole = suggestions.map { PageEdge.grown($0, in: small) }
                    return PageEdge.best(of: suggestions + whole, in: small).map { PageEdge.tightened($0, in: small) }
                }
                guard let grey = grey(cut(image, corners), longSide: CGFloat(PageCheck.longSide)) else { return }
                let check = PageCheck(grey)
                let sharpness = check.sharpness ?? 0
                if best.map({ sharpness > $0.sharpness }) ?? true {
                    best = (Choice(photo: photo, corners: corners, problem: check.problem), sharpness)
                }
            }
        }
        return best?.choice
    }

    /// The sharpest of the photos as it is, without looking for a page.
    func choosePhoto(from photos: [Data]) -> Choice? {
        var best: (photo: Data, sharpness: Double)?
        for photo in photos {
            autoreleasepool {
                guard let image = Self.upright(photo), let grey = grey(image, longSide: CGFloat(PageCheck.longSide)) else { return }
                let sharpness = PageCheck(grey).sharpness ?? 0
                if best.map({ sharpness > $0.sharpness }) ?? true { best = (photo, sharpness) }
            }
        }
        return best.map { Choice(photo: $0.photo, corners: nil, problem: nil) }
    }

    /// The words on a page as iOS reads them quickly: good enough to recognise the page.
    func words(on choice: Choice) -> [String] {
        autoreleasepool {
            guard let image = Self.upright(choice.photo) else { return [] }
            return jpeg(Self.scaled(cut(image, choice.corners), longSide: 2000, enlarges: false)).map { lines(in: $0) } ?? []
        }
    }

    /// `turns`: quarter turns clockwise.
    func develop(_ photo: Data, corners: PageCorners?, turns: Int) -> Pages? {
        autoreleasepool {
            guard let image = Self.upright(photo) else { return nil }
            var page = Self.scaled(cut(image, corners), longSide: Self.longSide, enlarges: false)
            let orientations: [CGImagePropertyOrientation] = [.up, .right, .down, .left]
            page = Self.atOrigin(page.oriented(orientations[turns & 3]))
            guard let plain = jpeg(page) else { return nil }
            guard let evened = evenLight(page), let bright = jpeg(evened) else { return Pages(plain: plain, bright: nil) }
            return Pages(plain: plain, bright: letters(in: bright) >= letters(in: plain) * 9 / 10 ? bright : nil)
        }
    }

    // MARK: Steps

    private static func upright(_ photo: Data) -> CIImage? {
        CIImage(data: photo, options: [.applyOrientationProperty: true]).map(atOrigin)
    }

    private func cut(_ image: CIImage, _ corners: PageCorners?) -> CIImage {
        guard let corners else { return image }
        let size = image.extent.size
        func place(_ point: PageCorners.Point) -> CGPoint { CGPoint(x: point.x * size.width, y: (1 - point.y) * size.height) }
        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = image
        filter.topLeft = place(corners.topLeft)
        filter.topRight = place(corners.topRight)
        filter.bottomRight = place(corners.bottomRight)
        filter.bottomLeft = place(corners.bottomLeft)
        guard let page = filter.outputImage, page.extent.width > 50, page.extent.height > 50, !page.extent.isInfinite else { return image }
        return Self.atOrigin(page)
    }

    private func evenLight(_ page: CIImage) -> CIImage? {
        guard let small = pixels(page, longSide: 1000),
            let light = PageLight(width: small.width, height: small.height, pixels: small.values)
        else { return nil }
        var gains: [Float] = []
        for gain in light.gains { gains.append(contentsOf: [gain, gain, gain, 1]) }
        let map = CIImage(
            bitmapData: gains.withUnsafeBytes { Data($0) }, bytesPerRow: light.columns * 16, size: CGSize(width: light.columns, height: light.rows),
            format: .RGBAf, colorSpace: nil)
        let size = page.extent.size
        let filter = CIFilter.multiplyCompositing()
        filter.inputImage = map.clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: size.width / CGFloat(light.columns), y: size.height / CGFloat(light.rows)))
            .cropped(to: page.extent)
        filter.backgroundImage = page
        return filter.outputImage?.cropped(to: page.extent)
    }

    /// How many letters iOS can read, quickly. Only to compare two versions of the same page.
    private func letters(in page: Data) -> Int { lines(in: page).map(\.count).reduce(0, +) }

    private func lines(in page: Data) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        guard (try? VNImageRequestHandler(data: page).perform([request])) != nil else { return [] }
        return (request.results ?? []).compactMap { $0.topCandidates(1).first }.filter { $0.confidence >= 0.3 }.map(\.string)
    }

    // MARK: Pixels

    private static func atOrigin(_ image: CIImage) -> CIImage {
        image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
    }

    private static func scaled(_ image: CIImage, longSide: CGFloat, enlarges: Bool) -> CIImage {
        let factor = longSide / max(image.extent.width, image.extent.height)
        guard factor < 1 || enlarges else { return image }
        let filter = CIFilter.lanczosScaleTransform()
        filter.inputImage = image
        filter.scale = Float(factor)
        filter.aspectRatio = 1
        return filter.outputImage.map(atOrigin) ?? image
    }

    private func jpeg(_ page: CIImage) -> Data? {
        // Whole pixels, otherwise a thin transparent line remains at the edge.
        let bounds = CGRect(x: 0, y: 0, width: page.extent.width.rounded(.down), height: page.extent.height.rounded(.down))
        guard let image = context.createCGImage(page, from: bounds, format: .RGBA8, colorSpace: Self.colours) else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: Self.quality)
    }

    private func pixels(_ page: CIImage, longSide: CGFloat) -> (width: Int, height: Int, values: [UInt8])? {
        let small = Self.scaled(page, longSide: longSide, enlarges: true)
        let width = Int(small.extent.width), height = Int(small.extent.height)
        guard width > 0, height > 0 else { return nil }
        var values = [UInt8](repeating: 0, count: width * height * 4)
        values.withUnsafeMutableBytes { buffer in
            context.render(
                small, toBitmap: buffer.baseAddress!, rowBytes: width * 4, bounds: CGRect(x: 0, y: 0, width: width, height: height),
                format: .RGBA8, colorSpace: Self.colours)
        }
        return (width, height, values)
    }

    private func grey(_ page: CIImage, longSide: CGFloat) -> GreyPicture? {
        guard let picture = pixels(page, longSide: longSide) else { return nil }
        var grey = [UInt8](repeating: 0, count: picture.width * picture.height)
        picture.values.withUnsafeBufferPointer { (values: UnsafeBufferPointer<UInt8>) in
            for index in grey.indices {
                let red = Int(values[index * 4]) * 54
                let green = Int(values[index * 4 + 1]) * 183
                let blue = Int(values[index * 4 + 2]) * 19
                grey[index] = UInt8((red + green + blue) >> 8)
            }
        }
        return GreyPicture(width: picture.width, height: picture.height, pixels: grey)
    }
}
