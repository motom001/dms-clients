import Foundation

/// A small picture in colour: red, green, blue and one unused byte per pixel, row by row from the top.
public struct ColourPicture: Sendable {
    public let width: Int
    public let height: Int
    public let pixels: [UInt8]

    public init?(width: Int, height: Int, pixels: [UInt8]) {
        guard width > 0, height > 0, pixels.count == width * height * 4 else { return nil }
        self.width = width
        self.height = height
        self.pixels = pixels
    }
}

/// Finds a letter by its four long straight edges, even when it lies on other white paper and is hardly brighter than
/// what is around it. A side counts by how much of it can be seen, not by how clear it is.
public enum PageLines {
    /// Long side of the picture that `page` wants.
    public static let longSide = 800
    /// From here on a page is believed.
    static let enough = 0.8
    private static let perFamily = 22
    private static let slopes = 81
    /// The steepest line in a family: about 27 degrees.
    private static let steepest = 0.5

    /// Where an edge runs and how it lies, one for each pixel. `along`: the slope of the edge, `none` where there is no edge.
    private struct Edges {
        static let none: Float = 100
        let width: Int
        let height: Int
        /// Seen from the left for `lying`, seen from the top otherwise: then x and y have changed places.
        var along: [Float]
        let strength: [Float]
    }

    private struct Line {
        /// At the start and at the end of the picture.
        let from: Double
        let to: Double
        /// How many of the steps up to here lie on an edge.
        let seen: [Int32]
        /// The same for how clear the edge is.
        let clear: [Float]
        let length: Int

        func at(_ position: Double) -> Double { from + (to - from) * position / Double(length) }

        func share(_ start: Double, _ end: Double) -> Double {
            let first = min(max(Int(start), 0), length), last = min(max(Int(end), 0), length)
            return last > first ? Double(seen[last] - seen[first]) / Double(last - first) : 0
        }

        func clearness(_ start: Double, _ end: Double) -> Double {
            let first = min(max(Int(start), 0), length), last = min(max(Int(end), 0), length)
            return last > first ? Double(clear[last] - clear[first]) / Double(last - first) : 0
        }
    }

    /// nil: nothing looks like a page.
    public static func page(in picture: ColourPicture) -> PageCorners? {
        let lying = edges(picture, isTurned: false), standing = edges(picture, isTurned: true)
        guard let best = ranked(lying, standing).first, best.score >= enough else { return nil }
        return fitted(best.corners, lying, standing)
    }

    /// Every page that four of the lines make, the likeliest first.
    static func ranked(_ picture: ColourPicture) -> [(corners: PageCorners, score: Double)] {
        ranked(edges(picture, isTurned: false), edges(picture, isTurned: true))
    }

    private static func ranked(_ lying: Edges, _ standing: Edges) -> [(corners: PageCorners, score: Double)] {
        let width = lying.width, height = lying.height
        guard width >= 100, height >= 100 else { return [] }
        let rows = lines(lying), columns = lines(standing)
        var found: [(corners: PageCorners, score: Double)] = []
        for (index, one) in rows.enumerated() {
            for other in rows[(index + 1)...] {
                let (top, bottom) = one.at(Double(width) / 2) < other.at(Double(width) / 2) ? (one, other) : (other, one)
                guard bottom.at(Double(width) / 2) - top.at(Double(width) / 2) > Double(height) * 0.3 else { continue }
                for (index, one) in columns.enumerated() {
                    for other in columns[(index + 1)...] {
                        let (left, right) = one.at(Double(height) / 2) < other.at(Double(height) / 2) ? (one, other) : (other, one)
                        guard right.at(Double(height) / 2) - left.at(Double(height) / 2) > Double(width) * 0.3 else { continue }
                        if let page = page(top, right, bottom, left, width: width, height: height) { found.append(page) }
                    }
                }
            }
        }
        return found.sorted { $0.score > $1.score }
    }

    private static func page(_ top: Line, _ right: Line, _ bottom: Line, _ left: Line, width: Int, height: Int) -> (corners: PageCorners, score: Double)? {
        let width = Double(width), height = Double(height)
        func meet(_ row: Line, _ column: Line) -> (x: Double, y: Double) {
            Self.meet((row.from, row.to), (column.from, column.to), width: width, height: height)
        }
        let corners = [meet(top, left), meet(top, right), meet(bottom, right), meet(bottom, left)]
        let rim = 3.0
        guard corners.allSatisfy({ $0.x > -rim && $0.y > -rim && $0.x < width + rim && $0.y < height + rim }) else { return nil }
        let shares = [
            top.share(corners[0].x, corners[1].x), right.share(corners[1].y, corners[2].y),
            bottom.share(corners[3].x, corners[2].x), left.share(corners[0].y, corners[3].y),
        ]
        guard let least = shares.min(), least > 0.3 else { return nil }
        // The edges of paper end at its corners. Those that go on belong to something larger, of which this is only a part.
        let more = 0.06 * height, gap = 5.0
        /// How clearly a side goes on behind one of its ends, compared with itself.
        func goesOn(_ line: Line, _ start: Double, _ end: Double, atStart: Bool) -> Double {
            let there = atStart ? line.clearness(start - more, start - gap) : line.clearness(end + gap, end + more)
            return min(1, there / max(line.clearness(start, end), 0.1))
        }
        func both(_ one: Double, _ other: Double) -> Double { (one + other + 2 * min(one, other)) / 4 }
        let part = max(
            both(goesOn(left, corners[0].y, corners[3].y, atStart: true), goesOn(right, corners[1].y, corners[2].y, atStart: true)),
            both(goesOn(left, corners[0].y, corners[3].y, atStart: false), goesOn(right, corners[1].y, corners[2].y, atStart: false)),
            both(goesOn(top, corners[0].x, corners[1].x, atStart: true), goesOn(bottom, corners[3].x, corners[2].x, atStart: true)),
            both(goesOn(top, corners[0].x, corners[1].x, atStart: false), goesOn(bottom, corners[3].x, corners[2].x, atStart: false)))
        func far(_ a: Int, _ b: Int) -> Double { hypot(corners[a].x - corners[b].x, corners[a].y - corners[b].y) }
        let across = (far(0, 1) + far(3, 2)) / 2, down = (far(1, 2) + far(0, 3)) / 2
        let shape = max(across, down) / min(across, down)
        let usual = max(0, 1 - abs(shape - 2.0.squareRoot()) / 0.25)
        let result = corners.map { PageCorners.Point(x: min(max($0.x / width, 0), 1), y: min(max($0.y / height, 0), 1)) }
        let page = PageCorners(topLeft: result[0], topRight: result[1], bottomRight: result[2], bottomLeft: result[3])
        let score = shares.map { $0 * $0 }.reduce(0, +) / 4 * 0.5 + least * least * 0.5 - part * 0.4 + usual * 0.15 + page.area * 0.15 - 0.15
        return (page, score)
    }

    // MARK: Corners

    /// Moves each side to where its edge runs on average, more exactly than the search for lines does.
    private static func fitted(_ corners: PageCorners, _ lying: Edges, _ standing: Edges) -> PageCorners {
        let width = Double(lying.width), height = Double(lying.height)
        func row(_ a: PageCorners.Point, _ b: PageCorners.Point) -> (from: Double, to: Double) {
            fitted((a.x * width, a.y * height), (b.x * width, b.y * height), lying)
        }
        func column(_ a: PageCorners.Point, _ b: PageCorners.Point) -> (from: Double, to: Double) {
            fitted((a.y * height, a.x * width), (b.y * height, b.x * width), standing)
        }
        // A hair inwards, so that no dark line of the table remains.
        func moved(_ line: (from: Double, to: Double), _ way: Double) -> (from: Double, to: Double) { (line.from + way, line.to + way) }
        let hair = max(width, height) * 0.0015
        let top = moved(row(corners.topLeft, corners.topRight), hair), bottom = moved(row(corners.bottomLeft, corners.bottomRight), -hair)
        let left = moved(column(corners.topLeft, corners.bottomLeft), hair), right = moved(column(corners.topRight, corners.bottomRight), -hair)
        func corner(_ row: (from: Double, to: Double), _ column: (from: Double, to: Double)) -> PageCorners.Point {
            let place = meet(row, column, width: width, height: height)
            return .init(x: min(max(place.x / width, 0), 1), y: min(max(place.y / height, 0), 1))
        }
        return PageCorners(topLeft: corner(top, left), topRight: corner(top, right), bottomRight: corner(bottom, right), bottomLeft: corner(bottom, left))
    }

    private static func fitted(_ start: (x: Double, y: Double), _ end: (x: Double, y: Double), _ edges: Edges) -> (from: Double, to: Double) {
        let length = Double(edges.width)
        var slope = (end.y - start.y) / max(end.x - start.x, 1), base = start.y - slope * start.x
        for reach in [4.0, 3, 2] {
            // The nearest edge at every step, and the straight line through all of them.
            var count = 0.0, x1 = 0.0, x2 = 0.0, y1 = 0.0, xy = 0.0
            for x in max(Int(start.x), 0)..<max(min(Int(end.x), edges.width), max(Int(start.x), 0)) {
                let middle = base + slope * Double(x)
                let near = (Int((middle - reach).rounded(.up))...Int((middle + reach).rounded(.up))).filter { y in
                    y >= 0 && y < edges.height && abs(Double(edges.along[y * edges.width + x]) - slope) < 0.2
                }
                guard let y = near.min(by: { abs(Double($0) - middle) < abs(Double($1) - middle) }) else { continue }
                count += 1
                x1 += Double(x)
                x2 += Double(x * x)
                y1 += Double(y)
                xy += Double(x * y)
            }
            let spread = count * x2 - x1 * x1
            guard count > 30, spread > 1 else { break }
            slope = (count * xy - x1 * y1) / spread
            base = (y1 - slope * x1) / count
        }
        return (base, base + slope * length)
    }

    /// Where a lying and a standing line meet, each given by where it starts and ends in the picture.
    private static func meet(
        _ row: (from: Double, to: Double), _ column: (from: Double, to: Double), width: Double, height: Double
    ) -> (x: Double, y: Double) {
        let a = (row.to - row.from) / width, b = (column.to - column.from) / height
        let y = (row.from + a * column.from) / (1 - a * b)
        return (column.from + b * y, y)
    }

    // MARK: Lines

    private static func lines(_ edges: Edges) -> [Line] {
        let width = edges.width, height = edges.height
        // Every pixel on an edge votes for the lines through it that run as the edge does there.
        let margin = Int(Double(width) * steepest / 2) + 1
        let places = height + 2 * margin
        var votes = [Int32](repeating: 0, count: slopes * places)
        let spread = 4
        func slope(_ index: Int) -> Double { (Double(index) / Double(slopes - 1) * 2 - 1) * steepest }
        for y in 0..<height {
            for x in 0..<width {
                let along = edges.along[y * width + x]
                guard abs(Double(along)) <= steepest else { continue }
                let middle = Int(((Double(along) / steepest + 1) / 2 * Double(slopes - 1)).rounded())
                for index in max(0, middle - spread)...min(slopes - 1, middle + spread) {
                    let place = Int((Double(y) - slope(index) * (Double(x) - Double(width) / 2)).rounded()) + margin
                    if place >= 1, place < places - 1 {
                        votes[index * places + place] += 2
                        votes[index * places + place - 1] += 1
                        votes[index * places + place + 1] += 1
                    }
                }
            }
        }
        let least = Int32(Double(width) * 0.2)
        let order = votes.indices.filter { votes[$0] > least }.sorted { votes[$0] > votes[$1] }
        var ends: [(from: Double, to: Double)] = []
        for index in order {
            let slope = slope(index / places), middle = Double(index % places - margin)
            let line = (from: middle - slope * Double(width) / 2, to: middle + slope * Double(width) / 2)
            if ends.contains(where: { abs($0.from - line.from) < 9 && abs($0.to - line.to) < 9 }) { continue }
            ends.append(line)
            if ends.count == perFamily { break }
        }
        return ends.map { line(from: $0.from, to: $0.to, edges) }
    }

    private static func line(from: Double, to: Double, _ edges: Edges) -> Line {
        let width = edges.width, slope = Float((to - from) / Double(width))
        // Folded paper is never quite straight.
        let reach = 3
        var seen: [Int32] = [0], clear: [Float] = [0]
        seen.reserveCapacity(width + 1)
        for x in 0..<width {
            let y = Int((from + (to - from) * (Double(x) + 0.5) / Double(width)).rounded())
            var isSeen = false, most: Float = 0
            for near in (y - reach)...(y + reach) where near >= 0 && near < edges.height {
                if abs(edges.along[near * width + x] - slope) < 0.2 {
                    isSeen = true
                    most = max(most, edges.strength[near * width + x])
                }
            }
            seen.append(seen[x] + (isSeen ? 1 : 0))
            clear.append(clear[x] + min(most, 20))
        }
        return Line(from: from, to: to, seen: seen, clear: clear, length: width)
    }

    // MARK: Edges

    /// The edges that run more or less from left to right. For the others the picture is laid on its side.
    private static func edges(_ picture: ColourPicture, isTurned: Bool) -> Edges {
        let width = isTurned ? picture.height : picture.width, height = isTurned ? picture.width : picture.height
        var right = [Float](repeating: 0, count: width * height), down = right, strength = right
        for channel in 0..<3 {
            var values = [Float](repeating: 0, count: width * height)
            for y in 0..<height {
                for x in 0..<width {
                    values[y * width + x] = Float(picture.pixels[(isTurned ? x * picture.width + y : y * width + x) * 4 + channel])
                }
            }
            withoutLetters(&values, width: width, height: height)
            smooth(&values, width: width, height: height)
            for y in 1..<(height - 1) {
                for x in 1..<(width - 1) {
                    let at = y * width + x
                    let a = values[at - width - 1], b = values[at - width], c = values[at - width + 1]
                    let d = values[at - 1], f = values[at + 1]
                    let g = values[at + width - 1], h = values[at + width], i = values[at + width + 1]
                    let dx = (c + 2 * f + i - a - 2 * d - g) / 8, dy = (g + 2 * h + i - a - 2 * b - c) / 8
                    let now = dx * dx + dy * dy
                    if now > strength[at] { (strength[at], right[at], down[at]) = (now, dx, dy) }
                }
            }
        }
        for at in strength.indices { strength[at] = strength[at].squareRoot() }
        // Most of a picture is plain, so the middle shows its grain.
        let sample = stride(from: 0, to: strength.count, by: 7).map { strength[$0] }.sorted()
        let least = max(0.8, sample[sample.count / 2] * 2.2)
        var along = [Float](repeating: Edges.none, count: width * height)
        for y in 2..<(height - 2) {
            for x in 2..<(width - 2) {
                let at = y * width + x
                guard strength[at] > least, abs(down[at]) >= abs(right[at]) else { continue }
                if strength[at] >= strength[at - width], strength[at] > strength[at + width] { along[at] = -right[at] / down[at] }
            }
        }
        return Edges(width: width, height: height, along: along, strength: strength)
    }

    /// Letters are dark and narrow, with paper beside them: what is darker for less than this many pixels disappears.
    /// The shadow along an edge of the paper is long and stays.
    private static func withoutLetters(_ values: inout [Float], width: Int, height: Int) {
        let reach = 7
        var row = [Float](repeating: 0, count: width), high = row
        for y in 0..<height {
            for x in 0..<width { row[x] = values[y * width + x] }
            for x in 0..<width {
                var most = row[x]
                for near in max(x - reach, 0)...min(x + reach, width - 1) { most = max(most, row[near]) }
                high[x] = most
            }
            for x in 0..<width {
                var least = high[x]
                for near in max(x - reach, 0)...min(x + reach, width - 1) { least = min(least, high[near]) }
                values[y * width + x] = least
            }
        }
    }

    /// Without the grain.
    private static func smooth(_ values: inout [Float], width: Int, height: Int) {
        var other = values
        for y in 0..<height {
            for x in 2..<(width - 2) {
                let at = y * width + x
                other[at] = (values[at - 2] + values[at + 2] + 4 * (values[at - 1] + values[at + 1]) + 6 * values[at]) / 16
            }
        }
        for y in 2..<(height - 2) {
            for x in 0..<width {
                let at = y * width + x
                values[at] = (other[at - 2 * width] + other[at + 2 * width] + 4 * (other[at - width] + other[at + width]) + 6 * other[at]) / 16
            }
        }
    }
}
