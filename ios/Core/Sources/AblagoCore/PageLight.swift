import Foundation

/// Evens out the light on a photographed page: finds out how bright the paper is in every place and says how much each
/// place has to be brightened. A cast of the light over
/// the whole page disappears, so that paper is white; the colours of a logo or a stamp stay.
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
    /// What makes the paper neutral in each place, without changing how bright it is.
    public let whites: [White]

    public struct White: Sendable, Equatable {
        public var red: Float = 1
        public var green: Float = 1
        public var blue: Float = 1
    }

    /// Paper with more colour than this is meant to be coloured, up to the first value it only looks so in this light.
    private static let cast = (light: 0.25, paper: 0.4)

    /// `pixels`: red, green, blue and one unused byte each, row by row from the top. About 1000 pixels on the long side.
    public init?(width: Int, height: Int, pixels: [UInt8]) {
        let columns = width / Self.cell, rows = height / Self.cell
        guard columns >= 4, rows >= 4, pixels.count == width * height * 4 else { return nil }
        self.columns = columns
        self.rows = rows

        // Paper lies between the letters, so the bright pixels of a cell show it.
        var light = [Double](repeating: 0, count: columns * rows)
        var tint = light
        var warm = light, cold = light
        for row in 0..<rows {
            for column in 0..<columns {
                let at = row * columns + column
                (light[at], tint[at], warm[at], cold[at]) = Self.brightPart(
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
        let share = min(max((Self.cast.paper - usualTint) / (Self.cast.paper - Self.cast.light), 0), 1)
        let red = Self.surface(warm, known, columns: columns, rows: rows), blue = Self.surface(cold, known, columns: columns, rows: rows)
        whites = zip(red, blue).map { red, blue in
            let red = exp(red * share), blue = exp(blue * share)
            let all = (red * 54 + 183 + blue * 19) / 256
            return White(red: Float(all / red), green: Float(all), blue: Float(all / blue))
        }
        Self.fill(&light, &known, columns: columns, rows: rows)
        light = Self.median(light, columns: columns, rows: rows)
        light = Self.smooth(light, columns: columns, rows: rows)
        gains = light.map { Float(min(max(Self.target / $0, 1), Self.highestGain)) }
    }

    private static func brightPart(_ pixels: [UInt8], width: Int, x: Int, y: Int) -> (light: Double, tint: Double, warm: Double, cold: Double) {
        var found: [(light: Int, at: Int)] = []
        found.reserveCapacity(cell * cell)
        for row in y..<(y + cell) {
            for column in x..<(x + cell) {
                let at = (row * width + column) * 4
                let red = Int(pixels[at]), green = Int(pixels[at + 1]), blue = Int(pixels[at + 2])
                found.append((red * 54 + green * 183 + blue * 19, at))
            }
        }
        found.sort { $0.light < $1.light }
        let bright = found[found.count * 4 / 5]
        let red = Double(pixels[bright.at]), green = Double(pixels[bright.at + 1]), blue = Double(pixels[bright.at + 2])
        let most = max(red, green, blue)
        let tint = most == 0 ? 0 : (most - min(red, green, blue)) / most
        return (Double(bright.light) / 256 / 255, tint, log(max(red, 1) / max(green, 1)), log(max(blue, 1) / max(green, 1)))
    }

    /// The even surface that comes closest to the known values. Light changes slowly across a page; what stands out, like
    /// a coloured box, is not the light and does not count.
    private static func surface(_ values: [Double], _ known: [Bool], columns: Int, rows: Int) -> [Double] {
        func terms(_ at: Int) -> [Double] {
            let x = Double(at % columns) / Double(columns) * 2 - 1, y = Double(at / columns) / Double(rows) * 2 - 1
            return [1, x, y, x * x, x * y, y * y]
        }
        var result = [Double](repeating: 0, count: values.count)
        var counts = known
        for round in 0..<4 {
            var sums = [[Double]](repeating: [Double](repeating: 0, count: 7), count: 6)
            for at in values.indices where counts[at] {
                let terms = terms(at)
                for row in 0..<6 {
                    for column in 0..<6 { sums[row][column] += terms[row] * terms[column] }
                    sums[row][6] += terms[row] * values[at]
                }
            }
            guard let factors = solved(sums) else { return result }
            result = values.indices.map { zip(terms($0), factors).map(*).reduce(0, +) }
            let limit = round == 0 ? 0.12 : 0.05
            counts = values.indices.map { known[$0] && abs(values[$0] - result[$0]) < limit }
        }
        return result
    }

    /// Six equations with six unknowns; the last column holds the right side.
    private static func solved(_ equations: [[Double]]) -> [Double]? {
        var all = equations
        for step in 0..<6 {
            guard let best = (step..<6).max(by: { abs(all[$0][step]) < abs(all[$1][step]) }), abs(all[best][step]) > 1e-6 else { return nil }
            all.swapAt(step, best)
            for row in 0..<6 where row != step {
                let factor = all[row][step] / all[step][step]
                for column in step...6 { all[row][column] -= factor * all[step][column] }
            }
        }
        return (0..<6).map { all[$0][6] / all[$0][$0] }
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
