import Foundation

/// A second look at where a page is said to lie. Recognition is sometimes wrong about a single picture; then the paper
/// does not end where its corners say.
public enum PageEdge {
    /// From here on the corners are believed.
    static let enough = 0.3
    /// Three of four clear sides are nearly as good as four.
    private static let nearly = 0.7
    /// A side counts as seen when this much of it is.
    private static let clearSide = 0.6
    /// How much larger a page gets by a dark bar at its rim, at most.
    private static let bar = 1.12
    /// How far both sides of an edge are compared, in relation to the long side of the picture.
    private static let reach = 0.015
    /// Difference in grey values from which paper and table count as different.
    private static let contrast = 10

    /// Whether each of the four sides can be seen. One that lies somewhere on the table gives a wrong page.
    public static func isSure(_ corners: PageCorners, in picture: GreyPicture) -> Bool { (sides(corners, in: picture).min() ?? 0) >= clearSide }

    /// Share of the outline along which it is brighter inside than outside, 0...1.
    static func score(_ corners: PageCorners, in picture: GreyPicture) -> Double { sides(corners, in: picture).reduce(0, +) / 4 }

    /// The same for each side, beginning at the top. The rim of the picture is no edge.
    static func sides(_ corners: PageCorners, in picture: GreyPicture) -> [Double] {
        let points = corners.points.map { (x: $0.x * Double(picture.width), y: $0.y * Double(picture.height)) }
        let middle = (x: points.map(\.x).reduce(0, +) / 4, y: points.map(\.y).reduce(0, +) / 4)
        let distance = max(2, Double(max(picture.width, picture.height)) * reach)
        func grey(_ x: Double, _ y: Double) -> Int? {
            guard x >= 0, y >= 0, x < Double(picture.width), y < Double(picture.height) else { return nil }
            return Int(picture.pixels[Int(y) * picture.width + Int(x)])
        }
        let steps = 40
        var shares: [Double] = []
        for (index, start) in points.enumerated() {
            let end = points[(index + 1) % 4]
            let length = hypot(end.x - start.x, end.y - start.y)
            guard length > 1 else { return [0, 0, 0, 0] }
            var found = 0
            var inward = (x: -(end.y - start.y) / length, y: (end.x - start.x) / length)
            if inward.x * (middle.x - start.x) + inward.y * (middle.y - start.y) < 0 { inward = (-inward.x, -inward.y) }
            for step in 0..<steps {
                let part = (Double(step) + 0.5) / Double(steps)
                let x = start.x + (end.x - start.x) * part, y = start.y + (end.y - start.y) * part
                guard let inside = grey(x + inward.x * distance, y + inward.y * distance),
                    let outside = grey(x - inward.x * distance, y - inward.y * distance)
                else { continue }
                if inside - outside > contrast { found += 1 }
            }
            shares.append(Double(found) / Double(steps))
        }
        return shares
    }

    /// The largest of the convincing suggestions: a dark bar at the top of a letter leaves a smaller, even clearer page
    /// below it, and nothing of a letter may be lost. nil: rather take the whole picture.
    /// White paper on a white table has hardly any edge, so without a convincing one the first suggestion counts, as
    /// long as it does not simply follow the rim of the picture.
    public static func best(of suggestions: [PageCorners], in picture: GreyPicture) -> PageCorners? {
        let scored = suggestions.map { corners in
            let sides = sides(corners, in: picture)
            return (corners: corners, score: sides.reduce(0, +) / 4, least: sides.min() ?? 0)
        }
        if let highest = scored.map(\.score).max(), highest >= enough {
            // Once a page with four clear sides is known, a larger one with a side somewhere on the table has to be nearly
            // the same: a dark bar is narrow, and the table is not part of the letter.
            let sure = scored.filter { $0.least >= clearSide }.map(\.corners.area).max()
            return scored.filter { $0.score >= highest * nearly && ($0.least >= clearSide || $0.corners.area <= (sure ?? 1) * bar) }
                .max { $0.corners.area < $1.corners.area }?.corners
        }
        return suggestions.first { corners in corners.points.filter { point in isAtRim(point.x) || isAtRim(point.y) }.count < 2 }
    }

    /// Folds divide a letter into parts that look like small pages. A side without an edge, where the paper simply goes on,
    /// moves outwards to the next clear edge. Without one it stays.
    public static func grown(_ corners: PageCorners, in picture: GreyPicture) -> PageCorners {
        let width = Double(picture.width), height = Double(picture.height)
        var points = corners.points.map { (x: $0.x * width, y: $0.y * height) }
        let reach = max(2, max(width, height) * reach)
        func grey(_ x: Double, _ y: Double) -> Int? {
            guard x >= 0, y >= 0, x < width, y < height else { return nil }
            return Int(picture.pixels[Int(y) * picture.width + Int(x)])
        }
        /// How bright it is outside of the line in relation to inside, at many places along it.
        func falls(_ start: (x: Double, y: Double), _ end: (x: Double, y: Double), out: (x: Double, y: Double)) -> [Double] {
            let steps = 40
            return (0..<steps).compactMap { step in
                let part = 0.05 + 0.9 * (Double(step) + 0.5) / Double(steps)
                let x = start.x + (end.x - start.x) * part, y = start.y + (end.y - start.y) * part
                guard let inside = grey(x - out.x * reach, y - out.y * reach), let outside = grey(x + out.x * reach, y + out.y * reach) else {
                    return nil
                }
                return Double(outside) / Double(max(inside, 1))
            }
        }
        /// Outwards from the side that begins at this corner.
        func way(_ index: Int) -> (one: (x: Double, y: Double), two: (x: Double, y: Double), length: Double) {
            // The neighbouring sides show which way the paper goes on.
            let start = points[index], end = points[(index + 1) % 4], before = points[(index + 3) % 4], after = points[(index + 2) % 4]
            let one = (x: start.x - before.x, y: start.y - before.y), two = (x: end.x - after.x, y: end.y - after.y)
            return (one, two, hypot(one.x + two.x, one.y + two.y))
        }
        // The clearest side shows how much darker the table is. A fold has a shadow too, but not such a dark one.
        var table = 1.0
        for index in 0..<4 {
            let (one, two, length) = way(index)
            guard length > 2 else { return corners }
            let sorted = falls(points[index], points[(index + 1) % 4], out: ((one.x + two.x) / length, (one.y + two.y) / length)).sorted()
            if sorted.count > 20 { table = min(table, sorted[sorted.count / 2]) }
        }
        guard table < 0.85 else { return corners }
        let limit = (1 + table) / 2
        func isEdge(_ falls: [Double]) -> Bool { falls.count > 20 && falls.count { $0 < limit } * 10 >= falls.count * 7 }
        for index in 0..<4 {
            let start = points[index], end = points[(index + 1) % 4]
            let (one, two, length) = way(index)
            let out = (x: (one.x + two.x) / length, y: (one.y + two.y) / length)
            if isEdge(falls(start, end, out: out)) { continue }
            let step = 2 / length
            for count in 1...Int(3 / step) {
                let far = Double(count) * step
                let a = (x: start.x + one.x * far, y: start.y + one.y * far), b = (x: end.x + two.x * far, y: end.y + two.y * far)
                guard grey(a.x, a.y) != nil, grey(b.x, b.y) != nil else { break }
                if isEdge(falls(a, b, out: out)) {
                    points[index] = a
                    points[(index + 1) % 4] = b
                    break
                }
            }
        }
        let result = points.map { PageCorners.Point(x: $0.x / width, y: $0.y / height) }
        return PageCorners(topLeft: result[0], topRight: result[1], bottomRight: result[2], bottomLeft: result[3])
    }

    /// Moves each side to where the paper really ends, so that neither a strip of the table remains nor a part of the
    /// page is missing. Only a little: finding the page is not the job here.
    public static func tightened(_ corners: PageCorners, in picture: GreyPicture) -> PageCorners {
        let width = Double(picture.width), height = Double(picture.height)
        let points = corners.points.map { (x: $0.x * width, y: $0.y * height) }
        let middle = (x: points.map(\.x).reduce(0, +) / 4, y: points.map(\.y).reduce(0, +) / 4)
        let most = max(width, height) * 0.03
        func grey(_ x: Double, _ y: Double) -> Int? {
            guard x >= 0, y >= 0, x < width, y < height else { return nil }
            return Int(picture.pixels[Int(y) * picture.width + Int(x)])
        }
        /// How far one end of a side has to go inwards. Each half on its own, because a side may also be tilted.
        func shift(_ start: (x: Double, y: Double), _ end: (x: Double, y: Double), _ inward: (x: Double, y: Double), parts: ClosedRange<Double>) -> Double? {
            let steps = 24
            var shares: [(way: Double, share: Double)] = []
            for way in stride(from: -most / 2, through: most, by: 0.5) {
                var found = 0
                for step in 0..<steps {
                    let part = parts.lowerBound + (parts.upperBound - parts.lowerBound) * (Double(step) + 0.5) / Double(steps)
                    let x = start.x + (end.x - start.x) * part + inward.x * way, y = start.y + (end.y - start.y) * part + inward.y * way
                    guard let inside = grey(x + inward.x * 2, y + inward.y * 2), let outside = grey(x - inward.x * 2, y - inward.y * 2) else { continue }
                    if inside - outside > contrast / 2 { found += 1 }
                }
                shares.append((way, Double(found) / Double(steps)))
            }
            // The outermost clear edge: behind it there may be another one, below a coloured bar.
            guard let highest = shares.map(\.share).max(), highest >= 0.6 else { return nil }
            let edge = shares.drop { $0.share < 0.6 }.prefix { $0.share >= 0.6 }
            return edge.isEmpty ? nil : (edge.first!.way + edge.last!.way) / 2
        }
        /// A side as a line: a point and a direction.
        var sides: [(at: (x: Double, y: Double), to: (x: Double, y: Double))] = []
        for (index, start) in points.enumerated() {
            let end = points[(index + 1) % 4]
            let length = hypot(end.x - start.x, end.y - start.y)
            guard length > 1 else { return corners }
            var inward = (x: -(end.y - start.y) / length, y: (end.x - start.x) / length)
            if inward.x * (middle.x - start.x) + inward.y * (middle.y - start.y) < 0 { inward = (-inward.x, -inward.y) }
            let first = shift(start, end, inward, parts: 0.06...0.44), second = shift(start, end, inward, parts: 0.56...0.94)
            let one = first ?? second ?? 0, two = second ?? first ?? 0
            // The two values hold for a quarter and three quarters of the side.
            let atStart = one - (two - one) / 2, atEnd = two + (two - one) / 2
            sides.append((
                (start.x + inward.x * atStart, start.y + inward.y * atStart), (end.x + inward.x * atEnd, end.y + inward.y * atEnd)))
        }
        var result: [PageCorners.Point] = []
        for index in 0..<4 {
            let a = sides[(index + 3) % 4], b = sides[index]
            let da = (x: a.to.x - a.at.x, y: a.to.y - a.at.y), db = (x: b.to.x - b.at.x, y: b.to.y - b.at.y)
            let cross = da.x * db.y - da.y * db.x
            guard abs(cross) > 1 else { return corners }
            let part = ((b.at.x - a.at.x) * db.y - (b.at.y - a.at.y) * db.x) / cross
            result.append(.init(x: min(max((a.at.x + da.x * part) / width, 0), 1), y: min(max((a.at.y + da.y * part) / height, 0), 1)))
        }
        return PageCorners(topLeft: result[0], topRight: result[1], bottomRight: result[2], bottomLeft: result[3])
    }

    private static func isAtRim(_ value: Double) -> Bool { value < 0.01 || value > 0.99 }
}
