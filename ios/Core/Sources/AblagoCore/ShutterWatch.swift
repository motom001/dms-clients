import Foundation

/// The four corners of a page in a picture, from 0 to 1, with 0/0 at the top left.
public struct PageCorners: Codable, Sendable, Equatable {
    public struct Point: Codable, Sendable, Equatable {
        public var x: Double
        public var y: Double
        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    public var topLeft: Point
    public var topRight: Point
    public var bottomRight: Point
    public var bottomLeft: Point

    public init(topLeft: Point, topRight: Point, bottomRight: Point, bottomLeft: Point) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomRight = bottomRight
        self.bottomLeft = bottomLeft
    }

    public var points: [Point] { [topLeft, topRight, bottomRight, bottomLeft] }

    /// Share of the picture that the page covers.
    public var area: Double {
        var sum = 0.0
        for (a, b) in zip(points, points.dropFirst() + points.prefix(1)) { sum += a.x * b.y - b.x * a.y }
        return abs(sum) / 2
    }

    /// How far the corner went that moved the most.
    public func distance(to other: PageCorners) -> Double {
        zip(points, other.points).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 0
    }

    /// How far the corners went on average. Calmer than `distance`, because recognition rarely errs at all four.
    func drift(to other: PageCorners) -> Double {
        zip(points, other.points).map { hypot($0.x - $1.x, $0.y - $1.y) }.reduce(0, +) / 4
    }

    /// The same page in the picture turned clockwise by so many quarters.
    public func turned(quarters: Int) -> PageCorners {
        guard quarters & 3 > 0 else { return self }
        func turn(_ point: Point) -> Point { Point(x: 1 - point.y, y: point.x) }
        return PageCorners(
            topLeft: turn(bottomLeft), topRight: turn(topLeft), bottomRight: turn(topRight), bottomLeft: turn(bottomRight)
        ).turned(quarters: (quarters & 3) - 1)
    }

    /// Named after where the corners lie in the picture, not after how the page was read.
    public var ordered: PageCorners {
        let middle = Point(x: points.map(\.x).reduce(0, +) / 4, y: points.map(\.y).reduce(0, +) / 4)
        let around = points.sorted { atan2($0.y - middle.y, $0.x - middle.x) < atan2($1.y - middle.y, $1.x - middle.x) }
        let first = around.indices.min { around[$0].x + around[$0].y < around[$1].x + around[$1].y } ?? 0
        return PageCorners(
            topLeft: around[first], topRight: around[(first + 1) % 4], bottomRight: around[(first + 2) % 4],
            bottomLeft: around[(first + 3) % 4])
    }

    /// Whether a corner lies at the rim of the picture: then the page probably goes on outside.
    var isCutOff: Bool { points.contains { min($0.x, $0.y, 1 - $0.x, 1 - $0.y) < 0.012 } }

    /// Whether it is seen from the side or lies askew. `ratio`: width of the picture to its height.
    func isAskew(ratio: Double) -> Bool {
        let sides = zip(points, points.dropFirst() + points.prefix(1)).map { (x: ($1.x - $0.x) * ratio, y: $1.y - $0.y) }
        let lengths = sides.map { hypot($0.x, $0.y) }
        guard let shortest = lengths.min(), shortest > 0 else { return true }
        for index in 0..<2 where min(lengths[index], lengths[index + 2]) < max(lengths[index], lengths[index + 2]) * 0.7 { return true }
        // Each side runs along the picture, give or take 25 degrees.
        return zip(sides, lengths).contains { side, length in max(abs(side.x), abs(side.y)) < length * 0.906 }
    }
}

/// Decides when the camera takes the picture by itself: the whole page lies in the picture, still, straight, large enough
/// and in the light. A hand is never quite still and recognition errs now and then, so single frames do not count.
/// After a picture it waits for another page: moving the iPhone over the same page is no new page.
public struct ShutterWatch: Sendable {
    public enum Hint: Sendable, Equatable {
        case search, closer, farther, straight, light, hold
        /// There is a page, but not all of its edges can be told from what lies around it.
        case edge
        /// All is well, the picture comes in a moment.
        case ready
        /// Take the picture now. Said once per page.
        case shoot
        /// This page is in the box; the next one may come.
        case next
    }

    /// The page as it lies there, without the trembling. nil: none to be seen.
    public private(set) var outline: PageCorners?

    static let steadyFor = 0.6
    static let smallest = 0.15
    /// This much a hand may move within `steadyFor`. The pictures are short, and the sharpest one wins.
    static let still = 0.04
    /// From one moment to the next only another page goes this far.
    static let anotherPage = 0.2
    /// The page may be missed for this long, for example because a frame was blurred.
    static let gap = 0.5
    /// Missed for this long, it has been taken away.
    static let gone = 1.0
    /// This long all four edges may be out of sight.
    static let unsure = 0.6
    private static let ratio = 4.0 / 3

    private var seen: [(time: Double, corners: PageCorners)] = []
    private var calm: [(time: Double, corners: PageCorners)] = []
    private var lastSeen = -Double.infinity
    private var goodSince: Double?
    private var unsureSince: Double?
    /// Where the page that was already photographed lies now.
    private var taken: PageCorners?
    private var isBack = false
    private var jumpedSince: Double?

    public init() {}

    /// `isSure`: all four edges of the page can be seen. Without them it is not taken by itself.
    public mutating func look(_ corners: PageCorners?, at time: Double, isFocusing: Bool, isDark: Bool, isSure: Bool = true) -> Hint {
        guard let corners else {
            if isBack { lastSeen = time; isBack = false }
            if time - lastSeen > Self.gap { forgetSight() }
            if time - lastSeen > Self.gone { taken = nil }
            return taken != nil ? .next : outline == nil ? .search : .hold
        }
        lastSeen = time
        seen.append((time, corners))
        seen.removeAll { time - $0.time > Self.gap }
        let now = Self.middle(seen.suffix(5).map(\.corners))
        outline = now
        calm.append((time, now))
        // One that is a little older than necessary remains, to know that the time is full.
        while calm.count > 1, time - calm[1].time >= Self.steadyFor { calm.removeFirst() }

        if let before = taken {
            if isBack || now.drift(to: before) < Self.anotherPage {
                // The hand wanders, the page is the same.
                taken = now
                isBack = false
                jumpedSince = nil
                return .next
            }
            // Recognition may be wrong for a moment.
            let since = jumpedSince ?? time
            jumpedSince = since
            if time - since < Self.gap { return .next }
            taken = nil
            jumpedSince = nil
        }

        if let hint = Self.problem(now, isDark: isDark) {
            goodSince = nil
            return hint
        }
        unsureSince = isSure ? nil : unsureSince ?? time
        if let unsureSince, time - unsureSince >= Self.unsure {
            goodSince = nil
            return .edge
        }
        let since = goodSince ?? time
        goodSince = since
        guard calm.allSatisfy({ $0.corners.drift(to: now) < Self.still }) else { return .hold }
        guard !isFocusing, time - since >= Self.steadyFor, let first = calm.first, time - first.time >= Self.steadyFor else { return .ready }
        guard isSure else { return .ready }
        taken = now
        return .shoot
    }

    /// The person pressed the button.
    public mutating func pressed() { taken = outline }

    /// The picture was no good or was thrown away: the same page counts again.
    public mutating func again() {
        taken = nil
        forgetSight()
    }

    /// Nobody was looking for a while. A page that has been photographed is most likely still the one lying there.
    public mutating func back() {
        forgetSight()
        isBack = taken != nil
    }

    private mutating func forgetSight() {
        seen = []
        calm = []
        outline = nil
        goodSince = nil
        unsureSince = nil
        jumpedSince = nil
    }

    private static func problem(_ corners: PageCorners, isDark: Bool) -> Hint? {
        if corners.isCutOff { return .farther }
        if corners.area < smallest { return .closer }
        if corners.isAskew(ratio: ratio) { return .straight }
        return isDark ? .light : nil
    }

    /// The middle value of each number: one or two wrong frames do not show.
    private static func middle(_ all: [PageCorners]) -> PageCorners {
        func middle(_ value: (PageCorners) -> Double) -> Double {
            let sorted = all.map(value).sorted(), half = sorted.count / 2
            return sorted.count % 2 == 1 ? sorted[half] : (sorted[half - 1] + sorted[half]) / 2
        }
        func point(_ corner: KeyPath<PageCorners, PageCorners.Point>) -> PageCorners.Point {
            .init(x: middle { $0[keyPath: corner].x }, y: middle { $0[keyPath: corner].y })
        }
        return PageCorners(
            topLeft: point(\.topLeft), topRight: point(\.topRight), bottomRight: point(\.bottomRight), bottomLeft: point(\.bottomLeft))
    }
}

/// Whether two pictures show the same page, judged by the words on them.
public enum SamePage {
    /// Two pages of one letter share the head and the foot, but not this much.
    static let share = 0.7
    static let fewest = 12

    public static func isSame(_ one: [String], _ other: [String]) -> Bool {
        let a = words(one), b = words(other)
        guard min(a.count, b.count) >= fewest else { return false }
        var left: [String: Int] = [:]
        for word in a { left[word, default: 0] += 1 }
        var common = 0
        for word in b where left[word, default: 0] > 0 {
            left[word, default: 0] -= 1
            common += 1
        }
        return Double(2 * common) / Double(a.count + b.count) >= share
    }

    private static func words(_ lines: [String]) -> [String] {
        lines.flatMap { $0.lowercased().split { !$0.isLetter && !$0.isNumber } }.map(String.init).filter { $0.count >= 3 }
    }
}
