import Foundation

/// Grey values of a picture, row by row from the top, 0 is black.
public struct GreyPicture: Sendable {
    public let width: Int
    public let height: Int
    public let pixels: [UInt8]

    public init?(width: Int, height: Int, pixels: [UInt8]) {
        guard width > 0, height > 0, pixels.count == width * height else { return nil }
        self.width = width
        self.height = height
        self.pixels = pixels
    }
}

/// Whether a photographed page can be read. Measured on the page alone, without the table around it, and with its long
/// side at `longSide` pixels, so that the numbers mean the same on every iPhone.
public struct PageCheck: Sendable, Equatable {
    public static let longSide = 2000

    public enum Problem: Sendable, Equatable { case blurred, dark }

    /// How much of the paper's brightness an edge loses from one pixel to the next: from 0 (washed out) to about 0.45
    /// (black writing, perfectly sharp). nil without any writing.
    public let sharpness: Double?
    /// Grey value of the paper, 0...1.
    public let paper: Double

    /// Measured with made-up letters: from here down text recognition loses words, no matter what one does afterwards.
    /// Sharp grey writing reaches 0.18.
    static let sharpEnough = 0.145
    static let brightEnough = 0.12

    public init(_ page: GreyPicture) {
        paper = Self.paper(page)
        let contrast = max(14, paper * 255 * 0.2)
        // A shaking hand blurs in one direction only, so the worse direction counts.
        let across = Self.steepness(page, contrast: contrast, vertical: false)
        let down = Self.steepness(page, contrast: contrast, vertical: true)
        sharpness = across.flatMap { a in down.map { min(a, $0) } }
    }

    public var problem: Problem? {
        if paper < Self.brightEnough { return .dark }
        if let sharpness, sharpness < Self.sharpEnough { return .blurred }
        return nil
    }

    private static func paper(_ page: GreyPicture) -> Double {
        var counts = [Int](repeating: 0, count: 256)
        for index in stride(from: 0, to: page.pixels.count, by: 7) { counts[Int(page.pixels[index])] += 1 }
        var left = counts.reduce(0, +) / 4
        for value in stride(from: 255, through: 0, by: -1) {
            left -= counts[value]
            if left <= 0 { return Double(value) / 255 }
        }
        return 0
    }

    /// The steepest edge of each small tile in relation to the paper there; then the typical value of the best tiles.
    /// Not in relation to the contrast: a shaken line is pale grey, but its edges are still narrow.
    private static func steepness(_ page: GreyPicture, contrast: Double, vertical: Bool) -> Double? {
        let tile = 16
        let step = vertical ? page.width : 1
        let length = vertical ? page.height : page.width
        let lines = vertical ? page.width : page.height
        let lineStep = vertical ? 1 : page.width
        guard length > tile + 4, lines > tile else { return nil }
        var values: [Double] = []
        page.pixels.withUnsafeBufferPointer { pixels in
            for line in stride(from: tile / 2, to: lines, by: 5) {
                for start in stride(from: 2, to: length - tile - 2, by: tile) {
                    var lowest = Int.max, highest = 0, steepest = 0, before = 0
                    for offset in 0..<tile {
                        let at = line * lineStep + (start + offset) * step
                        // Smoothed a little: otherwise the grain of a dark photo passes for sharp edges.
                        let value = Int(pixels[at - step]) + 2 * Int(pixels[at]) + Int(pixels[at + step])
                        lowest = min(lowest, value)
                        highest = max(highest, value)
                        if offset > 0 { steepest = max(steepest, abs(value - before)) }
                        before = value
                    }
                    let range = highest - lowest
                    if Double(range) / 4 >= contrast { values.append(Double(steepest) / Double(highest)) }
                }
            }
        }
        guard values.count >= 40 else { return nil }
        values.sort()
        return values[values.count * 3 / 4]
    }
}
