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
    /// From here on it is worth showing.
    static let possible = 0.6
    private static let perFamily = 22
    /// So many pages get a closer look when none is clear.
    private static let closer = 24
    /// And of all that comes from them, so many are followed along the folds.
    private static let closest = 40
    private static let a4 = 2.0.squareRoot()
    /// Folds and a camera that is not quite above it make a page a little shorter.
    private static let folded = 0.975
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
        /// How bright it is without letters and grain, all colours together.
        let light: [Float]

        /// The step in brightness across a line, on average from `first` to `last`, so many pixels beside it.
        func step(_ line: (base: Double, slope: Double), beside: Int, from first: Int, to last: Int) -> Float {
            var sum: Float = 0, count: Float = 0
            for x in stride(from: max(first, 0), to: min(last, width), by: 2) {
                let y = Int((line.base + line.slope * Double(x)).rounded()) + beside
                guard y >= 4, y < height - 4 else { continue }
                // A single dark spot is no edge.
                sum += min(max(light[(y + 2) * width + x] - light[(y - 2) * width + x], -12), 12)
                count += 1
            }
            return count > 4 ? sum / count : 0
        }

        func strength(at place: (x: Double, y: Double)) -> Float {
            strength[min(max(Int(place.y.rounded()), 0), height - 1) * width + min(max(Int(place.x), 0), width - 1)]
        }

        /// From here on such a step is more than the grain of the picture.
        func faint() -> Float {
            let long = max(width / 24, 12)
            var all: [Float] = []
            for y in stride(from: 8, to: height - 8, by: 5) {
                for x in stride(from: 4, to: width - long, by: long) { all.append(abs(step((Double(y), 0), beside: 0, from: x, to: x + long))) }
            }
            return all.isEmpty ? 1 : max(1, all.sorted()[all.count / 2] * 1.2)
        }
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

        var middle: Double { (from + to) / 2 }

        func share(_ start: Double, _ end: Double) -> Double {
            let first = min(max(Int(start), 0), length), last = min(max(Int(end), 0), length)
            return last > first ? Double(seen[last] - seen[first]) / Double(last - first) : 0
        }

        func clearness(_ start: Double, _ end: Double) -> Double {
            let first = min(max(Int(start), 0), length), last = min(max(Int(end), 0), length)
            return last > first ? Double(clear[last] - clear[first]) / Double(last - first) : 0
        }
    }

    /// Four sides that could be a page: top, right, bottom, left.
    private struct Candidate {
        let sides: [Line]
        let corners: [(x: Double, y: Double)]
        /// How much of each side can be seen.
        var shares: [Double]
        /// What the shape is worth, whatever can be seen of the sides.
        var shape: Double
        /// The side that was not seen, but follows from the other three.
        var guess: Int?

        var score: Double {
            let least = shares.min() ?? 0
            return shares.map { $0 * $0 }.reduce(0, +) / 4 * 0.5 + least * least * 0.5 + shape
        }

        func page(_ lying: Edges) -> PageCorners {
            let width = Double(lying.width), height = Double(lying.height)
            let result = corners.map { PageCorners.Point(x: min(max($0.x / width, 0), 1), y: min(max($0.y / height, 0), 1)) }
            return PageCorners(topLeft: result[0], topRight: result[1], bottomRight: result[2], bottomLeft: result[3])
        }
    }

    /// nil: nothing looks like a page.
    public static func page(in picture: ColourPicture) -> PageCorners? {
        find(in: picture).flatMap { $0.isSure ? $0.corners : nil }
    }

    /// `isSure` false: it looks like a page, but some of it is only guessed.
    public static func find(in picture: ColourPicture) -> (corners: PageCorners, isSure: Bool)? {
        likeliest(picture).flatMap { $0.score >= possible ? ($0.corners, $0.score >= enough) : nil }
    }

    static func likeliest(_ picture: ColourPicture) -> (corners: PageCorners, score: Double)? {
        let lying = edges(picture, isTurned: false), standing = edges(picture, isTurned: true)
        return best(lying, standing).map { (outermost($0, lying, standing), $0.score) }
    }

    /// Every page that four of the lines make, the likeliest first.
    static func ranked(_ picture: ColourPicture) -> [(corners: PageCorners, score: Double)] {
        let lying = edges(picture, isTurned: false), standing = edges(picture, isTurned: true)
        return candidates(lines(lying), lines(standing), lying).map { ($0.page(lying), $0.score) }
    }

    private static func best(_ lying: Edges, _ standing: Edges) -> Candidate? {
        guard lying.width >= 100, lying.height >= 100 else { return nil }
        let rows = lines(lying), columns = lines(standing)
        let straight = candidates(rows, columns, lying)
        if let best = straight.first, best.score >= enough { return widened(best, rows, columns, lying, standing) }
        // Folded paper has no straight sides, and on white paper one of them can hardly be seen: a closer look at the likeliest.
        let all = different(straight, lying) + different(guesses(rows, columns, lying, standing), lying)
        let faint = (lying.faint(), standing.faint())
        let likely = all.flatMap { traced($0, lying, standing, faint) }.sorted { $0.score > $1.score }.prefix(closest)
        return likely.map { followed($0, lying, standing, faint) }
            .max { $0.score < $1.score }.map { widened($0, rows, columns, lying, standing) }
    }

    /// A coloured bar at the rim of a letter has two clear edges. The outer one counts, if the neighbouring sides reach it.
    private static func widened(_ page: Candidate, _ rows: [Line], _ columns: [Line], _ lying: Edges, _ standing: Edges) -> Candidate {
        let width = Double(lying.width), height = Double(lying.height), most = max(width, height) * 0.03
        var page = page
        for side in 0..<4 {
            let edges = side % 2 == 0 ? lying : standing, isFirst = side == 0 || side == 3
            let old = ends(page.corners, side), score = page.score
            for line in side % 2 == 0 ? rows : columns {
                var sides = page.sides
                sides[side] = line
                guard var wider = candidate(sides, width: width, height: height) else { continue }
                let new = ends(wider.corners, side)
                let steps = [old.start.y - new.start.y, old.end.y - new.end.y].map { isFirst ? $0 : -$0 }
                guard let near = steps.min(), let far = steps.max(), near > 4, far < most, far - near < most / 4,
                    path(new.start, new.end, edges).share > 0.85
                else { continue }
                // Between the old and the new edge the paper has to go on: at its sides the edge is as clear there as elsewhere.
                let shares = [(side + 1) % 4, (side + 3) % 4].map { neighbour in
                    let (start, end) = ends(wider.corners, neighbour), edges = neighbour % 2 == 0 ? lying : standing
                    let clear = path(start, end, edges).places.map { place in
                        (isIn: isFirst ? place.x < start.x + far : place.x > end.x - far, step: edges.strength(at: place))
                    }
                    let usual = clear.map(\.step).sorted()
                    guard !usual.isEmpty else { return 0.0 }
                    return Double(clear.count { $0.isIn && $0.step > usual[usual.count / 2] * 0.4 }) / (far - 2)
                }
                guard shares[0] + shares[1] > 1 else { continue }
                // What it is worth does not change by a narrow strip.
                wider.shape += score - wider.score
                page = wider
                break
            }
        }
        return page
    }

    /// The likeliest ones, without those that are nearly the same as a likelier one.
    private static func different(_ pages: [Candidate], _ lying: Edges) -> [Candidate] {
        let near = Double(max(lying.width, lying.height)) * 0.02
        var kept: [Candidate] = []
        for page in pages {
            let isKnown = kept.contains { other in
                zip(page.corners, other.corners).allSatisfy { abs($0.x - $1.x) < near && abs($0.y - $1.y) < near }
            }
            if !isKnown { kept.append(page) }
            if kept.count == closer { break }
        }
        return kept
    }

    private static func candidates(_ rows: [Line], _ columns: [Line], _ lying: Edges) -> [Candidate] {
        let width = Double(lying.width), height = Double(lying.height)
        var found: [Candidate] = []
        for (top, bottom) in pairs(rows, apart: height * 0.3) {
            for (left, right) in pairs(columns, apart: width * 0.3) {
                if let one = candidate([top, right, bottom, left], width: width, height: height) { found.append(one) }
            }
        }
        return found.sorted { $0.score > $1.score }
    }

    private static func pairs(_ lines: [Line], apart: Double) -> [(Line, Line)] {
        let sorted = lines.sorted { $0.middle < $1.middle }
        return sorted.indices.flatMap { index in
            sorted[(index + 1)...].filter { $0.middle - sorted[index].middle > apart }.map { (sorted[index], $0) }
        }
    }

    private static func candidate(_ sides: [Line], guess: Int? = nil, width: Double, height: Double) -> Candidate? {
        let top = sides[0], right = sides[1], bottom = sides[2], left = sides[3]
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
        guard shares.indices.allSatisfy({ $0 == guess || shares[$0] > 0.3 }) else { return nil }
        // The edges of paper end at its corners. Those that go on belong to something larger, of which this is only a part.
        let more = 0.06 * height, gap = 5.0
        /// How clearly a side goes on behind one of its ends, compared with itself.
        func goesOn(_ line: Line, _ start: Double, _ end: Double, atStart: Bool) -> Double {
            let there = atStart ? line.clearness(start - more, start - gap) : line.clearness(end + gap, end + more)
            return min(1, there / max(line.clearness(start, end), 0.1))
        }
        let part = max(
            both(goesOn(left, corners[0].y, corners[3].y, atStart: true), goesOn(right, corners[1].y, corners[2].y, atStart: true)),
            both(goesOn(left, corners[0].y, corners[3].y, atStart: false), goesOn(right, corners[1].y, corners[2].y, atStart: false)),
            both(goesOn(top, corners[0].x, corners[1].x, atStart: true), goesOn(bottom, corners[3].x, corners[2].x, atStart: true)),
            both(goesOn(top, corners[0].x, corners[1].x, atStart: false), goesOn(bottom, corners[3].x, corners[2].x, atStart: false)))
        func far(_ a: Int, _ b: Int) -> Double { hypot(corners[a].x - corners[b].x, corners[a].y - corners[b].y) }
        let across = (far(0, 1) + far(3, 2)) / 2, down = (far(1, 2) + far(0, 3)) / 2
        let usual = max(0, 1 - abs(max(across, down) / min(across, down) - a4) / 0.25)
        var area = 0.0
        for (a, b) in zip(corners, corners.dropFirst() + corners.prefix(1)) { area += (a.x * b.y - b.x * a.y) / 2 }
        let shape = usual * 0.15 + abs(area) / width / height * 0.15 - part * 0.4 - 0.15
        return Candidate(sides: sides, corners: corners, shares: shares, shape: shape, guess: guess)
    }

    /// Counts most when it is true for both.
    private static func both(_ one: Double, _ other: Double) -> Double { (one + other + 2 * min(one, other)) / 4 }

    // MARK: A side that can hardly be seen

    /// Pages of which three sides are clear, with the fourth where it has to be on a sheet of A4.
    private static func guesses(_ rows: [Line], _ columns: [Line], _ lying: Edges, _ standing: Edges) -> [Candidate] {
        let width = Double(lying.width), height = Double(lying.height)
        let clearly = 0.45
        var found: [Candidate] = []
        func add(_ sides: [Line], _ guess: Int) {
            guard let one = candidate(sides, guess: guess, width: width, height: height) else { return }
            let clear = one.shares.indices.filter { $0 != guess }.map { one.shares[$0] }
            if clear.min() ?? 0 > clearly { found.append(one) }
        }
        /// The line between two places on the neighbouring sides, that far from the third side.
        func across(_ one: Line, _ other: Line, from third: Line, _ way: Double, _ edges: Edges) -> Line? {
            let long = Double(edges.width), wide = Double(edges.height)
            // `one` and `other` run across `third`, so in them its places have changed places too.
            let a = meet((third.from, third.to), (one.from, one.to), width: long, height: wide)
            let b = meet((third.from, third.to), (other.from, other.to), width: long, height: wide)
            func place(_ line: Line, _ start: (x: Double, y: Double), _ far: Double) -> (x: Double, y: Double) {
                let slope = (line.to - line.from) / wide, step = far / hypot(1, slope)
                return (start.x + slope * step, start.y + step)
            }
            let near = hypot(b.x - a.x, b.y - a.y)
            var c = place(one, a, near * way), d = place(other, b, near * way)
            // Seen at an angle the far side is shorter or longer. The middle between both counts.
            let middle = (near + hypot(d.x - c.x, d.y - c.y)) / 2
            (c, d) = (place(one, a, middle * way), place(other, b, middle * way))
            // Making a line takes a while, so first whether the three sides are any good.
            func isClear(_ line: Line, _ start: Double, _ end: Double) -> Bool { line.share(min(start, end), max(start, end)) > clearly }
            guard isClear(third, a.x, b.x), isClear(one, a.y, c.y), isClear(other, b.y, d.y) else { return nil }
            guard d.x - c.x > 30, min(c.y, d.y) > -3, max(c.y, d.y) < wide + 3 else { return nil }
            let slope = (d.y - c.y) / (d.x - c.x)
            guard abs(slope) <= steepest else { return nil }
            return line(from: c.y - slope * c.x, to: c.y + slope * (long - c.x), edges)
        }
        for (left, right) in pairs(columns, apart: width * 0.3) {
            for row in rows {
                if let top = across(left, right, from: row, -a4 * folded, lying) { add([top, right, row, left], 0) }
                if let bottom = across(left, right, from: row, a4 * folded, lying) { add([row, right, bottom, left], 2) }
            }
        }
        for (top, bottom) in pairs(rows, apart: height * 0.3) {
            for column in columns {
                if let left = across(top, bottom, from: column, -1 / a4, standing) { add([top, column, bottom, left], 3) }
                if let right = across(top, bottom, from: column, 1 / a4, standing) { add([top, right, bottom, column], 1) }
            }
        }
        func worth(_ one: Candidate) -> Double {
            one.shares.indices.filter { $0 != one.guess }.map { one.shares[$0] * one.shares[$0] }.reduce(0, +) / 3 + one.shape
        }
        return found.map { ($0, worth($0)) }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    /// The same page with the guessed side wherever there is a trace of it.
    private static func traced(_ page: Candidate, _ lying: Edges, _ standing: Edges, _ faint: (Float, Float)) -> [Candidate] {
        guard let guess = page.guess else { return [page] }
        let (start, end) = ends(page.corners, guess)
        return traces(start, end, guess % 2 == 0 ? lying : standing, faint: guess % 2 == 0 ? faint.0 : faint.1).compactMap { line, share in
            var sides = page.sides
            sides[guess] = line
            guard var moved = candidate(sides, guess: guess, width: Double(lying.width), height: Double(lying.height)) else { return nil }
            moved.shares[guess] = max(moved.shares[guess], share)
            return moved
        }
    }

    /// The same page, its sides followed along the folds.
    private static func followed(_ page: Candidate, _ lying: Edges, _ standing: Edges, _ faint: (Float, Float)) -> Candidate {
        var page = page
        // How much of a side is missing at its start and at its end.
        var missing: [(start: Double, end: Double)] = []
        for side in 0..<4 {
            let (start, end) = ends(page.corners, side)
            let seen = pieces(start, end, side % 2 == 0 ? lying : standing, faint: side % 2 == 0 ? faint.0 : faint.1)
            page.shares[side] = max(page.shares[side], seen.reduce(0, +) / Double(seen.count))
            missing.append((1 - seen[0], 1 - seen[seen.count - 1]))
        }
        // Where two sides end before they reach the next one, that one is not where the paper ends.
        let short = max(
            min(missing[3].start, missing[1].start), min(missing[3].end, missing[1].end),
            min(missing[0].start, missing[2].start), min(missing[0].end, missing[2].end))
        page.shape -= short * 0.3
        return page
    }

    /// How much can be seen of each piece of a side. Where the edge is lost, a faint step at the same place counts too.
    private static func pieces(_ start: (x: Double, y: Double), _ end: (x: Double, y: Double), _ edges: Edges, faint: Float) -> [Double] {
        let parts = 14, size = (end.x - start.x) / Double(parts), slope = (end.y - start.y) / (end.x - start.x)
        guard size > 5 else { return [0] }
        var seen = [Double](repeating: 0, count: parts), beside = seen
        for place in path(start, end, edges).places {
            let part = min(max(Int((place.x - start.x) / size), 0), parts - 1)
            seen[part] += 1
            beside[part] += place.y - start.y - slope * (place.x - start.x)
        }
        for part in 0..<parts where seen[part] > 0 { (seen[part], beside[part]) = (min(1, seen[part] / size), beside[part] / seen[part]) }
        let clear = (0..<parts).filter { seen[$0] >= 0.5 }
        func step(_ part: Int, _ beside: Int) -> Float {
            let first = start.x + size * Double(part)
            return edges.step((start.y - slope * start.x, slope), beside: beside, from: Int(first), to: Int(first + size))
        }
        // Brighter or darker inside, but the same all along.
        let way: Float = clear.reduce(0) { $0 + step($1, Int(beside[$1].rounded())) } < 0 ? -1 : 1
        for part in 0..<parts where seen[part] < 0.5 {
            guard let near = clear.min(by: { abs($0 - part) < abs($1 - part) }) else { break }
            let place = Int(beside[near].rounded())
            if (place - 1...place + 1).contains(where: { step(part, $0) * way >= faint * 1.5 }) { seen[part] = 0.7 }
        }
        return seen
    }

    /// Both ends of a side as its picture shows them: for the standing ones x and y have changed places.
    private static func ends(_ corners: [(x: Double, y: Double)], _ side: Int) -> (start: (x: Double, y: Double), end: (x: Double, y: Double)) {
        switch side {
        case 0: (corners[0], corners[1])
        case 1: ((corners[1].y, corners[1].x), (corners[2].y, corners[2].x))
        case 2: (corners[3], corners[2])
        default: ((corners[0].y, corners[0].x), (corners[3].y, corners[3].x))
        }
    }

    /// White paper on white paper differs by one or two grey values, less than the grain. All along a side it adds up:
    /// the lines near this one with the same small step nearly everywhere.
    private static func traces(
        _ start: (x: Double, y: Double), _ end: (x: Double, y: Double), _ edges: Edges, faint least: Float
    ) -> [(line: Line, share: Double)] {
        let parts = 16, reach = Int(Double(max(edges.width, edges.height)) * 0.06), size = 2 * reach + 1
        let slope = (end.y - start.y) / max(end.x - start.x, 1), length = end.x - start.x
        let middle = (base: start.y - slope * start.x, slope: slope)
        guard length > 60 else { return [] }
        var steps = [Float](repeating: 0, count: parts * size)
        for part in 0..<parts {
            let first = Int(start.x + length * (0.02 + 0.96 * Double(part) / Double(parts)))
            let last = Int(start.x + length * (0.02 + 0.96 * Double(part + 1) / Double(parts)))
            for place in 0..<size { steps[part * size + place] = edges.step(middle, beside: place - reach, from: first, to: last) }
        }
        var found: [(share: Double, sum: Float, from: Int, to: Int)] = []
        for from in 1..<(size - 1) {
            for to in max(1, from - reach / 2)...min(size - 2, from + reach / 2) {
                var up = 0, down = 0, sum: Float = 0
                var highs: (sum: Float, squares: Float) = (0, 0), lows = highs
                for part in 0..<parts {
                    let place = part * size + from + ((to - from) * (2 * part + 1) + parts) / (2 * parts)
                    let high = max(steps[place - 1], steps[place], steps[place + 1]), low = min(steps[place - 1], steps[place], steps[place + 1])
                    if high >= least { up += 1 }
                    if low <= -least { down += 1 }
                    sum += steps[place]
                    highs = (highs.sum + high, highs.squares + high * high)
                    lows = (lows.sum - low, lows.squares + low * low)
                }
                // Even less than the grain counts when it is the same all along.
                func even(_ all: (sum: Float, squares: Float)) -> Double {
                    let middle = Double(all.sum) / Double(parts), spread = Double(all.squares) / Double(parts) - middle * middle
                    return middle < 1 ? 0 : min(0.9, middle / max(spread, 0.1).squareRoot() * 0.3)
                }
                let share = max(Double(max(up, down)) / Double(parts), even(highs), even(lows))
                if share >= 0.5 { found.append((share, abs(sum), from, to)) }
            }
        }
        found.sort { ($0.share, $0.sum) > ($1.share, $1.sum) }
        var kept: [(share: Double, sum: Float, from: Int, to: Int)] = []
        for one in found where !kept.contains(where: { abs($0.from + $0.to - one.from - one.to) < reach / 2 }) {
            kept.append(one)
            if kept.count == 4 { break }
        }
        return kept.map { one in
            let a = start.y + Double(one.from - reach), b = end.y + Double(one.to - reach), way = (b - a) / length
            return (line(from: a - way * start.x, to: a + way * (Double(edges.width) - start.x), edges), one.share)
        }
    }

    // MARK: Folds

    /// Follows the edge near a line: at a fold the paper stands up, so its side has a bend there. `places`: how far the
    /// edge lies beside the line at each step, nil where there is none.
    private static func path(
        _ start: (x: Double, y: Double), _ end: (x: Double, y: Double), _ edges: Edges
    ) -> (share: Double, places: [(x: Double, y: Double)]) {
        let reach = Int(Double(max(edges.width, edges.height)) * 0.025), size = 2 * reach + 1
        let first = max(Int(start.x) + 2, 0), last = min(Int(end.x) - 2, edges.width)
        guard last - first > 30 else { return (0, []) }
        let slope = (end.y - start.y) / (end.x - start.x)
        func isEdge(_ x: Int, _ place: Int) -> Bool {
            let y = Int((start.y + slope * (Double(x) - start.x)).rounded()) + place - reach
            return y >= 0 && y < edges.height && abs(edges.along[y * edges.width + x] - Float(slope)) < 0.25
        }
        // The way with the most edge on it. Every step aside costs, and so does being far away.
        var worth = [Float](repeating: 0, count: size), next = worth
        let far = (0..<size).map { 0.15 * Float(abs($0 - reach)) / Float(reach) }
        var came = [Int8](repeating: 0, count: (last - first) * size)
        came.withUnsafeMutableBufferPointer { came in
            for x in first..<last {
                worth.withUnsafeBufferPointer { worth in
                    next.withUnsafeMutableBufferPointer { next in
                        for place in 0..<size {
                            var most = worth[place], from: Int8 = 0
                            if place > 0, worth[place - 1] - 0.6 > most { (most, from) = (worth[place - 1] - 0.6, -1) }
                            if place < size - 1, worth[place + 1] - 0.6 > most { (most, from) = (worth[place + 1] - 0.6, 1) }
                            next[place] = most + (isEdge(x, place) ? 1 : 0) - far[place]
                            came[(x - first) * size + place] = from
                        }
                    }
                }
                swap(&worth, &next)
            }
        }
        var place = worth.indices.max { worth[$0] < worth[$1] } ?? reach
        var places: [(x: Double, y: Double)] = []
        for x in (first..<last).reversed() {
            if let near = [0, -1, 1].map({ place + $0 }).first(where: { $0 >= 0 && $0 < size && isEdge(x, $0) }) {
                places.append((Double(x), start.y + slope * (Double(x) - start.x) + Double(near - reach)))
            }
            place += Int(came[(x - first) * size + place])
        }
        return (Double(places.count) / Double(last - first), places)
    }

    /// Moves each side as far out as the paper goes: at a fold it stands up and sticks out, and nothing may be cut off.
    private static func outermost(_ page: Candidate, _ lying: Edges, _ standing: Edges) -> PageCorners {
        let width = Double(lying.width), height = Double(lying.height)
        // A hair inwards, so that no dark line of the table remains.
        let hair = max(width, height) * 0.0015
        let lines = (0..<4).map { side -> (from: Double, to: Double) in
            let (start, end) = ends(page.corners, side), edges = side % 2 == 0 ? lying : standing
            let isFirst = side == 0 || side == 3, long = Double(edges.width)
            let (share, places) = path(start, end, edges)
            guard share > 0.4, let line = outermost(places, isFirst: isFirst) else { return (page.sides[side].from, page.sides[side].to) }
            let way = isFirst ? hair : -hair
            return (line.base + way, line.base + line.slope * long + way)
        }
        func corner(_ row: Int, _ column: Int) -> PageCorners.Point {
            let place = meet(lines[row], lines[column], width: width, height: height)
            return .init(x: min(max(place.x / width, 0), 1), y: min(max(place.y / height, 0), 1))
        }
        return PageCorners(topLeft: corner(0, 3), topRight: corner(0, 1), bottomRight: corner(2, 1), bottomLeft: corner(2, 3))
    }

    /// The straight line that has the whole edge on its inner side and lies as close to it as possible.
    private static func outermost(_ places: [(x: Double, y: Double)], isFirst: Bool) -> (base: Double, slope: Double)? {
        guard places.count > 30, let low = places.map(\.x).min(), let high = places.map(\.x).max(), high > low else { return nil }
        // The middle value of every short piece: single pixels do not count.
        let parts = 24, size = (high - low) / Double(parts) + 0.001
        var pieces = [[(x: Double, y: Double)]](repeating: [], count: parts)
        for place in places { pieces[min(Int((place.x - low) / size), parts - 1)].append(place) }
        let points = pieces.filter { $0.count >= 4 }.map { piece in
            (x: piece.map(\.x).reduce(0, +) / Double(piece.count), y: piece.map(\.y).sorted()[piece.count / 2])
        }
        guard points.count >= 4 else { return nil }
        let sign = isFirst ? 1.0 : -1
        var best: (base: Double, slope: Double)?, least = Double.infinity
        for (index, a) in points.enumerated() {
            for b in points[(index + 1)...] {
                let slope = (b.y - a.y) / (b.x - a.x), base = a.y - slope * a.x
                let inside = points.map { ($0.y - base - slope * $0.x) * sign }
                // Half a pixel is no bend.
                guard inside.allSatisfy({ $0 > -0.7 }) else { continue }
                let sum = inside.reduce(0, +)
                if sum < least { (best, least) = ((base, slope), sum) }
            }
        }
        return best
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
        var right = [Float](repeating: 0, count: width * height), down = right, strength = right, light = right
        for channel in 0..<3 {
            var values = [Float](repeating: 0, count: width * height)
            picture.pixels.withUnsafeBufferPointer { pixels in
                values.withUnsafeMutableBufferPointer { values in
                    let next = isTurned ? picture.width * 4 : 4, below = isTurned ? 4 : picture.width * 4
                    for y in 0..<height { for x in 0..<width { values[y * width + x] = Float(pixels[y * below + x * next + channel]) } }
                }
            }
            withoutLetters(&values, width: width, height: height)
            smooth(&values, width: width, height: height)
            for at in values.indices { light[at] += values[at] }
            values.withUnsafeBufferPointer { values in
                right.withUnsafeMutableBufferPointer { right in
                    down.withUnsafeMutableBufferPointer { down in
                        strength.withUnsafeMutableBufferPointer { strength in
                            for y in 1..<(height - 1) {
                                for at in (y * width + 1)..<(y * width + width - 1) {
                                    let a = values[at - width - 1], b = values[at - width], c = values[at - width + 1]
                                    let d = values[at - 1], f = values[at + 1]
                                    let g = values[at + width - 1], h = values[at + width], i = values[at + width + 1]
                                    let dx = (c + 2 * f + i - a - 2 * d - g) / 8, dy = (g + 2 * h + i - a - 2 * b - c) / 8
                                    let now = dx * dx + dy * dy, isMore = now > strength[at]
                                    strength[at] = isMore ? now : strength[at]
                                    right[at] = isMore ? dx : right[at]
                                    down[at] = isMore ? dy : down[at]
                                }
                            }
                        }
                    }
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
        return Edges(width: width, height: height, along: along, strength: strength, light: light)
    }

    /// Letters are dark and narrow, with paper beside them: what is darker for less than this many pixels disappears.
    /// The shadow along an edge of the paper is long and stays.
    private static func withoutLetters(_ values: inout [Float], width: Int, height: Int) {
        let reach = 7, long = width + 2 * reach
        var row = [Float](repeating: 0, count: long)
        values.withUnsafeMutableBufferPointer { values in
            row.withUnsafeMutableBufferPointer { row in
                /// The largest of the 15 values from each place on, by doubling: 2, 4, 8 and then twice 8.
                func most() {
                    for step in [1, 2, 4, 7] { for x in 0..<(long - step) { row[x] = max(row[x], row[x + step]) } }
                }
                for y in 0..<height {
                    let start = y * width
                    // First the brightest nearby, then the darkest of those: the darkest is the brightest of the negative values.
                    for sign: Float in [1, -1] {
                        for x in 0..<width { row[x + reach] = values[start + x] * sign }
                        for x in 0..<reach { (row[x], row[long - 1 - x]) = (values[start] * sign, values[start + width - 1] * sign) }
                        most()
                        for x in 0..<width { values[start + x] = row[x] * sign }
                    }
                }
            }
        }
    }

    /// Without the grain.
    private static func smooth(_ values: inout [Float], width: Int, height: Int) {
        var other = values
        values.withUnsafeMutableBufferPointer { values in
            other.withUnsafeMutableBufferPointer { other in
                for y in 0..<height {
                    for at in (y * width + 2)..<(y * width + width - 2) {
                        let near = values[at - 1] + values[at + 1], far = values[at - 2] + values[at + 2]
                        other[at] = (far + 4 * near + 6 * values[at]) / 16
                    }
                }
                for at in (2 * width)..<((height - 2) * width) {
                    let near = other[at - width] + other[at + width], far = other[at - 2 * width] + other[at + 2 * width]
                    values[at] = (far + 4 * near + 6 * other[at]) / 16
                }
            }
        }
    }
}
