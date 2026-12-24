import Foundation

/// Evens out the light on a photographed page: finds out how bright the paper is in every place and says how much each
/// place has to be brightened. Colours stay, because every place gets one factor for red, green and blue together.
public struct PageLight: Sendable, Equatable {
    /// Pixels of the small picture that make one cell.
    public static let cell = 12
    /// More would only bring up the grain of the photo.
    public static let highestGain = 4.0
    private static let target = 0.96

    public let columns: Int
    public let rows: Int
    /// Row by row from the top, each at least 1.
    public let gains: [Float]

    /// `pixels`: red, green, blue and one unused byte each, row by row from the top. About 1000 pixels on the long side.
    public init?(width: Int, height: Int, pixels: [UInt8]) {
        let columns = width / Self.cell, rows = height / Self.cell
        guard columns >= 4, rows >= 4, pixels.count == width * height * 4 else { return nil }
        self.columns = columns
        self.rows = rows

        // Paper lies between the letters, so the bright pixels of a cell show it.
        var light = [Double](repeating: 0, count: columns * rows)
        var tint = light
        for row in 0..<rows {
            for column in 0..<columns {
                (light[row * columns + column], tint[row * columns + column]) = Self.brightPart(
                    pixels, width: width, x: column * width / columns, y: row * height / rows)
            }
        }
        let paper = light.sorted()[light.count * 9 / 10]
        let usualTint = tint.sorted()[tint.count / 2]
        guard paper > 0.02 else { return nil }

        // A coloured bar or a dark picture is no shadow. There the light of the paper around it counts.
        var known = zip(light, tint).map { $0 > paper * 0.22 && $1 < usualTint + 0.22 }
        // Where a bar meets the table, both colours mix to a grey that looks like a shadow: a lone spot is not believed.
        let before = known
        for row in 0..<rows {
            for column in 0..<columns where before[row * columns + column] {
                var sure = 0, all = 0
                Self.neighbours(row, column, rows, columns) { sure += before[$0] ? 1 : 0; all += 1 }
                if sure * 2 < all { known[row * columns + column] = false }
            }
        }
        guard known.count(where: { $0 }) >= known.count / 5 else { return nil }
        Self.fill(&light, &known, columns: columns, rows: rows)
        light = Self.median(light, columns: columns, rows: rows)
        light = Self.smooth(light, columns: columns, rows: rows)
        gains = light.map { Float(min(max(Self.target / $0, 1), Self.highestGain)) }
    }

    private static func brightPart(_ pixels: [UInt8], width: Int, x: Int, y: Int) -> (light: Double, tint: Double) {
        var found: [(light: Int, tint: Double)] = []
        found.reserveCapacity(cell * cell)
        for row in y..<(y + cell) {
            for column in x..<(x + cell) {
                let at = (row * width + column) * 4
                let red = Int(pixels[at]), green = Int(pixels[at + 1]), blue = Int(pixels[at + 2])
                let most = max(red, green, blue)
                found.append((red * 54 + green * 183 + blue * 19, most == 0 ? 0 : Double(most - min(red, green, blue)) / Double(most)))
            }
        }
        found.sort { $0.light < $1.light }
        let bright = found[found.count * 4 / 5]
        return (Double(bright.light) / 256 / 255, bright.tint)
    }

    /// Unknown cells take the mean of their known neighbours, from the edge inwards.
    private static func fill(_ values: inout [Double], _ known: inout [Bool], columns: Int, rows: Int) {
        while known.contains(false) {
            let before = known
            for row in 0..<rows {
                for column in 0..<columns where !before[row * columns + column] {
                    var sum = 0.0, count = 0.0
                    neighbours(row, column, rows, columns) { if before[$0] { sum += values[$0]; count += 1 } }
                    if count > 0 {
                        values[row * columns + column] = sum / count
                        known[row * columns + column] = true
                    }
                }
            }
        }
    }

    private static func median(_ values: [Double], columns: Int, rows: Int) -> [Double] {
        map(columns, rows) { row, column in
            var near: [Double] = []
            neighbours(row, column, rows, columns) { near.append(values[$0]) }
            return near.sorted()[near.count / 2]
        }
    }

    private static func smooth(_ values: [Double], columns: Int, rows: Int) -> [Double] {
        map(columns, rows) { row, column in
            var sum = values[row * columns + column] * 2, count = 2.0
            neighbours(row, column, rows, columns) { sum += values[$0]; count += 1 }
            return sum / count
        }
    }

    private static func map(_ columns: Int, _ rows: Int, _ value: (Int, Int) -> Double) -> [Double] {
        (0..<rows * columns).map { value($0 / columns, $0 % columns) }
    }

    /// The cell itself and up to eight around it.
    private static func neighbours(_ row: Int, _ column: Int, _ rows: Int, _ columns: Int, _ body: (Int) -> Void) {
        for y in max(row - 1, 0)...min(row + 1, rows - 1) {
            for x in max(column - 1, 0)...min(column + 1, columns - 1) { body(y * columns + x) }
        }
    }
}
