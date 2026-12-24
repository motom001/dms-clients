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
}

/// Decides when the camera takes the picture by itself: the page lies still, is large enough, sharp and in the light.
/// After a picture it waits until the page is gone or has moved, so that no page is taken twice.
public struct ShutterWatch: Sendable {
    public enum Hint: Sendable, Equatable {
        case search, closer, light, hold
        /// Take the picture now. Said once per page.
        case shoot
        /// This page is in the box; the next one may come.
        case next
    }

    static let steadyFor = 0.8
    static let smallest = 0.15
    static let still = 0.02
    static let anotherPage = 0.08
    /// The page may be missed for this long, for example because a frame was blurred.
    static let gap = 0.5

    private var anchor: PageCorners?
    private var since = 0.0
    private var lastSeen = -Double.infinity
    private var taken: PageCorners?

    public init() {}

    public mutating func look(_ corners: PageCorners?, at time: Double, isFocusing: Bool, isDark: Bool) -> Hint {
        guard let corners else {
            if time - lastSeen > Self.gap {
                anchor = nil
                taken = nil
            }
            return taken != nil ? .next : anchor == nil ? .search : .hold
        }
        lastSeen = time
        if let taken {
            if corners.distance(to: taken) < Self.anotherPage { return .next }
            self.taken = nil
        }
        if anchor.map({ corners.distance(to: $0) > Self.still }) ?? true {
            anchor = corners
            since = time
        }
        if corners.area < Self.smallest {
            since = time
            return .closer
        }
        if isDark {
            since = time
            return .light
        }
        if isFocusing { since = time }
        guard time - since >= Self.steadyFor else { return .hold }
        taken = corners
        return .shoot
    }

    /// The person pressed the button.
    public mutating func pressed() { taken = anchor }

    /// The picture was no good: the same page counts again.
    public mutating func again() {
        taken = nil
        anchor = nil
    }
}
