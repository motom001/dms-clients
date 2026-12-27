import Foundation
import Testing

@testable import AblagoCore

/// Made-up pages: black bars like letters on paper, with light, blur and grain as wanted.
private struct Paper {
    var width = 600
    var height = 800
    var blur = 0
    /// How far the hand moved while the picture was taken, in pixels, diagonally.
    var shake = 1
    var light: (Int, Int) -> Double = { _, _ in 0.8 }

    func isInk(_ x: Int, _ y: Int) -> Bool { x > 60 && x < width - 60 && y % 24 < 12 && x % 9 < 3 }

    func grey() -> GreyPicture {
        var values = (0..<width * height).map { index in
            let ink = (0..<shake).count { isInk(index % width - $0, index / width - $0) }
            return 1 - 0.9 * Double(ink) / Double(shake)
        }
        for _ in 0..<blur { values = soften(values) }
        let pixels = values.enumerated().map { index, value in
            UInt8(min(max(value * light(index % width, index / width) * 255 + Double(index * 7919 % 5) - 2, 0), 255))
        }
        return GreyPicture(width: width, height: height, pixels: pixels)!
    }

    private func soften(_ values: [Double]) -> [Double] {
        var result = values
        for y in 1..<height - 1 {
            for x in 1..<width - 1 {
                let at = y * width + x
                result[at] = (values[at] * 2 + values[at - 1] + values[at + 1] + values[at - width] + values[at + width]) / 6
            }
        }
        return result
    }
}

@Suite struct PageCheckTests {
    @Test func sharpPagePasses() {
        #expect(PageCheck(Paper().grey()).problem == nil)
    }

    @Test func moreBlurGivesASmallerNumber() throws {
        let values = try [0, 3, 12].map { try #require(PageCheck(Paper(blur: $0).grey()).sharpness) }
        #expect(values[0] > values[1] && values[1] > values[2])
    }

    @Test func blurredPageIsFound() {
        #expect(PageCheck(Paper(blur: 14).grey()).problem == .blurred)
    }

    /// Such a picture still has narrow edges, only pale ones.
    @Test func shakenPageIsFound() {
        #expect(PageCheck(Paper(shake: 14).grey()).problem == .blurred)
    }

    @Test func shadowIsNoProblemButNightIs() {
        #expect(PageCheck(Paper(light: { x, _ in x < 300 ? 0.35 : 0.8 }).grey()).problem == nil)
        #expect(PageCheck(Paper(light: { _, _ in 0.07 }).grey()).problem == .dark)
    }

    @Test func emptyPageIsNotCalledBlurred() {
        let page = GreyPicture(width: 600, height: 800, pixels: [UInt8](repeating: 200, count: 480_000))!
        #expect(PageCheck(page).sharpness == nil)
        #expect(PageCheck(page).problem == nil)
    }

    @Test func refusesWrongSizes() {
        #expect(GreyPicture(width: 3, height: 3, pixels: [0]) == nil)
        #expect(PageLight(width: 600, height: 800, pixels: [0]) == nil)
    }
}

@Suite struct PageLightTests {
    /// Paper with a shadow on the left, and a rectangle of another colour at 240...359 / 240...359.
    private func light(_ rectangle: (red: Double, green: Double, blue: Double)) throws -> PageLight {
        var pixels: [UInt8] = []
        for y in 0..<720 {
            for x in 0..<600 {
                let shade = x < 180 ? 0.4 : 0.8
                let inside = (240..<360).contains(x) && (240..<360).contains(y)
                let colour = inside ? rectangle : (red: 1.0, green: 0.97, blue: 0.9)
                pixels += [colour.red, colour.green, colour.blue, 1].map { UInt8($0 * shade * 255) }
            }
        }
        return try #require(PageLight(width: 600, height: 720, pixels: pixels))
    }

    @Test func liftsTheShadowToTheLevelOfTheRest() throws {
        let page = try light((1, 0.97, 0.9))
        #expect(page.columns == 50 && page.rows == 60)
        let shadow = Double(page.gains[30 * 50 + 5]) * 0.4, rest = Double(page.gains[30 * 50 + 40]) * 0.8
        #expect(abs(shadow - rest) < 0.02)
    }

    @Test func colouredBarKeepsItsColour() throws {
        let page = try light((0.1, 0.3, 0.6))
        #expect(abs(page.gains[25 * 50 + 25] - page.gains[25 * 50 + 45]) < 0.02)
    }

    /// Paper in one colour, with a blue logo.
    private func paper(_ colour: (red: Double, green: Double, blue: Double)) throws -> (paper: [Double], logo: [Double]) {
        var pixels: [UInt8] = []
        let logo = [0.1, 0.3, 0.6]
        for y in 0..<720 {
            // Daylight at the top, a lamp at the bottom.
            let warm = Double(y) / 720 * 0.1
            for x in 0..<600 {
                let inside = (300..<400).contains(x) && (60..<100).contains(y)
                let now = inside ? logo : [colour.red - 0.1 + warm, colour.green, colour.blue - warm]
                pixels += (now + [0]).map { UInt8($0 * 255) }
            }
        }
        let light = try #require(PageLight(width: 600, height: 720, pixels: pixels))
        func seen(_ x: Int, _ y: Int) -> [Double] {
            let at = (y * 600 + x) * 4, cell = y / 12 * 50 + x / 12, white = light.whites[cell]
            return zip([white.red, white.green, white.blue], 0..<3).map { Double($0 * light.gains[cell]) * Double(pixels[at + $1]) / 255 }
        }
        return (seen(100, 600), seen(350, 80))
    }

    @Test func whitePaperBecomesWhiteAndALogoStaysBlue() throws {
        let seen = try paper((0.95, 0.9, 0.9))
        #expect(seen.paper.max()! - seen.paper.min()! < 0.03 && seen.paper.min()! > 0.9)
        #expect(seen.logo[2] > seen.logo[0] * 3)
    }

    @Test func yellowPaperStaysYellow() throws {
        let seen = try paper((0.95, 0.85, 0.5))
        #expect(seen.paper[2] < seen.paper[0] * 0.6)
    }

    @Test func neverDarkensAndNeverExaggerates() throws {
        let page = try light((0.02, 0.02, 0.02))
        #expect(page.gains.allSatisfy { $0 >= 1 && Double($0) <= PageLight.highestGain })
    }

    @Test func blackPictureGivesNothing() {
        #expect(PageLight(width: 120, height: 120, pixels: [UInt8](repeating: 0, count: 57600)) == nil)
    }
}

@Suite struct ShutterWatchTests {
    private func page(_ shift: Double = 0, size: Double = 0.7) -> PageCorners {
        let low = 0.1 + shift, high = 0.1 + shift + size
        return PageCorners(
            topLeft: .init(x: low, y: low), topRight: .init(x: high, y: low),
            bottomRight: .init(x: high, y: high), bottomLeft: .init(x: low, y: high))
    }

    /// Looks ten times a second and gives back the last hint and how often it wanted a picture.
    private func watch(
        _ watch: inout ShutterWatch, from start: Double, for duration: Double, focusing: Bool = false, dark: Bool = false,
        _ corners: (Int) -> PageCorners?
    ) -> (last: ShutterWatch.Hint, shots: Int) {
        var last = ShutterWatch.Hint.search, shots = 0
        for step in 0..<Int(duration * 10) {
            last = watch.look(corners(step), at: start + Double(step) / 10, isFocusing: focusing, isDark: dark)
            if last == .shoot { shots += 1 }
        }
        return (last, shots)
    }

    @Test func stillPageIsTakenOnce() {
        var shutter = ShutterWatch()
        let result = watch(&shutter, from: 0, for: 5) { _ in page() }
        #expect(result.shots == 1 && result.last == .next)
    }

    @Test func pageWithoutClearEdgesIsNotTakenByItself() {
        var shutter = ShutterWatch(), last = ShutterWatch.Hint.search, shots = 0
        func look(_ step: Int, isSure: Bool) {
            last = shutter.look(page(), at: Double(step) / 10, isFocusing: false, isDark: false, isSure: isSure)
            if last == .shoot { shots += 1 }
        }
        for step in 0..<30 { look(step, isSure: false) }
        #expect(last == .edge && shots == 0)
        // Now and then a frame without them does no harm.
        for step in 30..<50 { look(step, isSure: step % 4 != 0) }
        #expect(shots == 1)
    }

    @Test func movingFocusingDarkOrSmallPageIsNotTaken() {
        var shutter = ShutterWatch()
        #expect(watch(&shutter, from: 0, for: 3) { page(Double($0 % 10) * 0.03 - 0.05, size: 0.6) } == (.hold, 0))
        shutter = ShutterWatch()
        #expect(watch(&shutter, from: 0, for: 3, focusing: true) { _ in page() }.shots == 0)
        shutter = ShutterWatch()
        #expect(watch(&shutter, from: 0, for: 3, dark: true) { _ in page() } == (.light, 0))
        shutter = ShutterWatch()
        #expect(watch(&shutter, from: 0, for: 3) { _ in page(size: 0.3) } == (.closer, 0))
    }

    /// Each corner trembles by itself, and now and then recognition is completely wrong.
    private func trembling(_ step: Int, _ corners: PageCorners) -> PageCorners {
        func noise(_ number: Int) -> Double { Double((step * 37 + number * 53) % 21 - 10) / 10 * 0.025 }
        var result = step % 6 == 4 ? page(0.15, size: 0.4) : corners
        result.topLeft.x += noise(1)
        result.topRight.y += noise(2)
        result.bottomRight.x += noise(3)
        result.bottomLeft.y += noise(4)
        return result
    }

    @Test func handThatTremblesALittleIsStillEnough() {
        var shutter = ShutterWatch()
        #expect(watch(&shutter, from: 0, for: 1.5) { trembling($0, page()) }.shots == 1)
    }

    @Test func frameIsCalmerThanRecognition() throws {
        var shutter = ShutterWatch(), way = 0.0, shownWay = 0.0
        var before: PageCorners?, shownBefore: PageCorners?
        for step in 0..<40 {
            let corners = trembling(step, page())
            _ = shutter.look(corners, at: Double(step) / 10, isFocusing: false, isDark: false)
            let shown = try #require(shutter.outline)
            if step > 5, let before, let shownBefore {
                way += corners.drift(to: before)
                shownWay += shown.drift(to: shownBefore)
            }
            (before, shownBefore) = (corners, shown)
        }
        #expect(shownWay < way / 3)
    }

    @Test func frameMovesAlongWithThePage() throws {
        var shutter = ShutterWatch()
        // The answer comes 60 ms after the picture, and the hand moves the page by a fifth of the picture in a second.
        func place(_ time: Double) -> PageCorners { page(time * 0.2 - 0.05, size: 0.6) }
        for step in 0..<10 {
            let time = Double(step) / 10
            _ = shutter.look(place(time), at: time, now: time + 0.06, isFocusing: false, isDark: false)
            if step >= 3 { #expect(try #require(shutter.outline).drift(to: place(time + 0.06)) < 0.003) }
        }
    }

    @Test func frameFollowsWhileThePictureIsTaken() throws {
        var shutter = ShutterWatch(), shots = 0
        for step in 0..<20 {
            let hint = shutter.look(page(Double(step) * 0.001), at: Double(step) / 10, isFocusing: false, isDark: false, isBusy: true)
            if hint == .shoot { shots += 1 }
        }
        #expect(shots == 0)
        #expect(try #require(shutter.outline).drift(to: page(0.019)) < 0.006)
    }

    @Test func shapeThatNoPaperHasIsNotShown() {
        // Three right corners, the fourth far out at the rim, as on a desk mat with a printed calendar.
        var strange = page()
        strange.topRight = .init(x: 0.995, y: 0.02)
        strange.topLeft = .init(x: 0.22, y: 0.2)
        var shutter = ShutterWatch(), last = ShutterWatch.Hint.search
        for step in 0..<20 { last = shutter.look(strange, at: Double(step) / 10, isFocusing: false, isDark: false, isSure: false) }
        #expect(shutter.outline == nil && last == .edge)
        // The last good frame remains for a moment.
        shutter = ShutterWatch()
        _ = shutter.look(page(), at: 0, isFocusing: false, isDark: false)
        _ = shutter.look(strange, at: 0.1, isFocusing: false, isDark: false, isSure: false)
        #expect(shutter.outline == page())
        // Seen a little from the side is no reason to hide it.
        var tilted = page()
        tilted.topLeft.x += 0.05
        tilted.topRight.x -= 0.05
        #expect(tilted.isPlausible(ratio: 4.0 / 3) && !strange.isPlausible(ratio: 4.0 / 3))
    }

    @Test func pageThatIsCutOffOrAskewIsNotTaken() {
        var shutter = ShutterWatch()
        #expect(watch(&shutter, from: 0, for: 3) { _ in page(-0.095) } == (.farther, 0))
        var askew = page()
        askew.topLeft = .init(x: 0.3, y: 0.2)
        askew.topRight = .init(x: 0.6, y: 0.2)
        shutter = ShutterWatch()
        #expect(watch(&shutter, from: 0, for: 3) { _ in askew } == (.straight, 0))
        let turned = PageCorners(
            topLeft: .init(x: 0.5, y: 0.1), topRight: .init(x: 0.8, y: 0.5), bottomRight: .init(x: 0.5, y: 0.9), bottomLeft: .init(x: 0.2, y: 0.5))
        shutter = ShutterWatch()
        #expect(watch(&shutter, from: 0, for: 3) { _ in turned } == (.straight, 0))
    }

    @Test func wanderingOverTheSamePageTakesItOnce() {
        var shutter = ShutterWatch()
        let shots = watch(&shutter, from: 0, for: 2) { _ in page(size: 0.4) }.shots
        #expect(shots == 1)
        #expect(watch(&shutter, from: 2, for: 4) { page(Double($0) * 0.01, size: 0.4) } == (.next, 0))
    }

    @Test func anotherPageInAnotherPlaceIsTaken() {
        var shutter = ShutterWatch()
        _ = watch(&shutter, from: 0, for: 2) { _ in page(size: 0.4) }
        #expect(watch(&shutter, from: 2, for: 3) { _ in page(0.4, size: 0.4) }.shots == 1)
    }

    @Test func lookingAtThePagesMakesNoNewPage() {
        var shutter = ShutterWatch()
        _ = watch(&shutter, from: 0, for: 2) { _ in page(size: 0.4) }
        shutter.back()
        #expect(watch(&shutter, from: 60, for: 4) { _ in page(0.3, size: 0.4) } == (.next, 0))
    }

    @Test func nextPageIsTakenAfterTheFirstIsGone() {
        var shutter = ShutterWatch()
        _ = watch(&shutter, from: 0, for: 2) { _ in page() }
        #expect(watch(&shutter, from: 2, for: 1.5) { _ in nil }.last == .search)
        #expect(watch(&shutter, from: 3.5, for: 2) { _ in page() }.shots == 1)
    }

    @Test func oneMissedFrameDoesNotMatter() {
        var shutter = ShutterWatch()
        #expect(watch(&shutter, from: 0, for: 3) { $0 % 4 == 3 ? nil : page() }.shots == 1)
    }

    @Test func badPictureIsTakenAgain() {
        var shutter = ShutterWatch()
        _ = watch(&shutter, from: 0, for: 2) { _ in page() }
        shutter.again()
        #expect(watch(&shutter, from: 2, for: 2) { _ in page() }.shots == 1)
    }

    @Test func pressedByHandCountsToo() {
        var shutter = ShutterWatch()
        _ = shutter.look(page(), at: 0, isFocusing: false, isDark: false)
        shutter.pressed()
        #expect(watch(&shutter, from: 0.1, for: 3) { _ in page() } == (.next, 0))
    }
}

@Suite struct PageEdgeTests {
    private func corners(_ left: Double, _ top: Double, _ right: Double, _ bottom: Double) -> PageCorners {
        PageCorners(
            topLeft: .init(x: left, y: top), topRight: .init(x: right, y: top),
            bottomRight: .init(x: right, y: bottom), bottomLeft: .init(x: left, y: bottom))
    }

    /// Paper from 20 to 80 percent of the picture on a table.
    private func picture(table: UInt8) -> GreyPicture {
        let pixels = (0..<300 * 400).map { index -> UInt8 in
            (60..<240).contains(index % 300) && (80..<320).contains(index / 300) ? 220 : table
        }
        return GreyPicture(width: 300, height: 400, pixels: pixels)!
    }

    @Test func rightCornersWinOverWrongOnes() {
        let right = corners(0.2, 0.2, 0.8, 0.8), wrong = corners(0, 0.75, 1, 1)
        let table = picture(table: 50)
        #expect(PageEdge.score(right, in: table) > 0.9)
        #expect(PageEdge.score(wrong, in: table) < 0.1)
        #expect(PageEdge.best(of: [wrong, right], in: table) == right)
    }

    @Test func darkBarAtTheTopBelongsToThePage() {
        let table = picture(table: 50)
        var pixels = table.pixels
        for y in 80..<100 { for x in 60..<240 { pixels[y * 300 + x] = 45 } }
        let letter = GreyPicture(width: 300, height: 400, pixels: pixels)!
        let whole = corners(0.2, 0.2, 0.8, 0.8), withoutBar = corners(0.2, 0.25, 0.8, 0.8)
        #expect(PageEdge.best(of: [withoutBar, whole], in: letter) == whole)
    }

    @Test func looseCornersMoveToTheEdgeOfThePaper() {
        let table = picture(table: 50)
        let right = corners(0.2, 0.2, 0.8, 0.8)
        #expect(PageEdge.tightened(corners(0.185, 0.19, 0.812, 0.815), in: table).distance(to: right) < 0.006)
        #expect(PageEdge.tightened(corners(0.205, 0.205, 0.8, 0.795), in: table).distance(to: right) < 0.006)
        // A tilted side.
        var tilted = right
        tilted.topLeft.y = 0.185
        #expect(PageEdge.tightened(tilted, in: table).distance(to: right) < 0.006)
        // No edge to see: nothing moves.
        #expect(PageEdge.tightened(right, in: picture(table: 218)).distance(to: right) < 0.001)
    }

    @Test func partBetweenTwoFoldsGrowsToTheWholePage() {
        // Three parts that catch the light differently, with a shadow at each fold.
        let table = picture(table: 50)
        var pixels = table.pixels
        for y in 80..<320 {
            for x in 60..<240 { pixels[y * 300 + x] = y % 80 < 3 ? 170 : [215, 190, 220][(y - 80) / 80] }
        }
        let letter = GreyPicture(width: 300, height: 400, pixels: pixels)!
        let whole = corners(0.2, 0.2, 0.8, 0.8)
        #expect(PageEdge.grown(corners(0.2, 0.4, 0.8, 0.6), in: letter).distance(to: whole) < 0.02)
        #expect(PageEdge.grown(whole, in: letter) == whole)
        let white = picture(table: 218)
        #expect(PageEdge.grown(corners(0.2, 0.4, 0.8, 0.6), in: white) == corners(0.2, 0.4, 0.8, 0.6))
    }

    @Test func sideInTheMiddleOfTheTableIsNotBelieved() {
        let table = picture(table: 90), right = corners(0.2, 0.2, 0.8, 0.8), tooLong = corners(0.2, 0.2, 0.8, 0.95)
        #expect(PageEdge.isSure(right, in: table) && !PageEdge.isSure(tooLong, in: table))
        #expect(PageEdge.best(of: [tooLong, right], in: table) == right)
    }

    @Test func withoutAnyEdgeTheFirstReasonableSuggestionCounts() {
        let white = picture(table: 218)
        let page = corners(0.2, 0.2, 0.8, 0.8)
        #expect(PageEdge.best(of: [page], in: white) == page)
        #expect(PageEdge.best(of: [corners(0, 0.75, 1, 1)], in: white) == nil)
        #expect(PageEdge.best(of: [], in: white) == nil)
    }
}

@Suite struct PageLinesTests {
    /// A letter with two folds and text on something else. Another sheet lies below it, a little to the right.
    private func picture(table: Double, sheet: Double?, hasLetter: Bool = true) throws -> ColourPicture {
        let width = 600, height = 800
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                // How far inside of the paper, which lies a little turned.
                func inside(_ left: Double, _ top: Double, _ right: Double, _ bottom: Double, turn: Double) -> Double {
                    let u = Double(x) + turn * Double(y), v = Double(y) - turn * Double(x)
                    return min(u - left, right - u, v - top, bottom - v)
                }
                var value = table
                if let sheet, inside(180, 40, 580, 600, turn: -0.03) > 0 { value = sheet }
                let depth = inside(90, 90, 510, 690, turn: 0.04)
                if hasLetter {
                    if depth > 0 {
                        let v = Double(y) - 0.04 * Double(x)
                        value = v < 290 ? 246 : v < 490 ? 236 : 242
                        if abs(v - 290) < 1.5 || abs(v - 490) < 1.5 { value -= 14 }
                        if depth > 50, y % 18 < 6, x % 7 < 3, x % 60 > 12 { value = 60 }
                    } else if depth > -6 {
                        // The shadow of the paper.
                        value -= 9 + depth * 1.5
                    }
                }
                let grain = Double((x * 7919 + y * 104_729) % 7) - 3
                for channel in 0..<3 { pixels[(y * width + x) * 4 + channel] = UInt8(min(max(value + grain, 0), 255)) }
            }
        }
        return try #require(ColourPicture(width: width, height: height, pixels: pixels))
    }

    /// The corners in pixels, from u = x + 0.04 y and v = y - 0.04 x.
    private func isRight(_ page: PageCorners?) -> Bool {
        guard let page else { return false }
        let places: [(u: Double, v: Double)] = [(90, 90), (510, 90), (510, 690), (90, 690)]
        for (point, place) in zip(page.points, places) {
            let x = (place.u - 0.04 * place.v) / 1.0016
            let y = (place.v + 0.04 * place.u) / 1.0016
            if hypot(point.x * 600 - x, point.y * 800 - y) >= 6 { return false }
        }
        return true
    }

    @Test func findsWhitePaperOnAWhiteTableAndOnOtherPaper() throws {
        #expect(isRight(PageLines.page(in: try picture(table: 238, sheet: nil))))
        #expect(isRight(PageLines.page(in: try picture(table: 225, sheet: 244))))
    }

    @Test func findsPaperOnADarkTable() throws {
        #expect(isRight(PageLines.page(in: try picture(table: 60, sheet: nil))))
        #expect(isRight(PageLines.page(in: try picture(table: 60, sheet: 240))))
    }

    /// A letter with bent sides on a white desk mat: at the folds it sticks out, and its upper edge is hardly there.
    /// Beside and above it the mat is printed with boxes and a calendar.
    @Test func findsAFoldedLetterOnAPrintedDeskMat() throws {
        let width = 600, height = 800
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        /// How far the sides go out between the upper and the lower end.
        func bend(_ y: Double) -> Double { y < 330 ? (y - 170) / 160 * 14 : y < 520 ? 14 - (y - 330) / 190 * 10 : 4 - (y - 520) / 180 * 4 }
        for y in 0..<height {
            for x in 0..<width {
                var value = 214.0
                let isBox = (y > 30 && y < 60 || y > 90 && y < 120) && x % 150 < 110
                if isBox, x % 150 < 2 || x % 150 > 107 || [31, 32, 58, 59, 91, 92, 118, 119].contains(y) { value = 120 }
                if x > 500, y > 180, y % 14 < 7, x % 16 < 9 { value = 110 }
                let left = 100 - bend(Double(y)), right = 480 + bend(Double(y))
                if y >= 170, y < 700, Double(x) >= left, Double(x) < right {
                    value = y < 330 ? 216.5 : y < 520 ? 226 : 219
                    if y > 220, y < 660, y % 18 < 6, x % 7 < 3, x > 140, x < 440 { value = 60 }
                } else if y >= 170, y < 706, Double(x) >= left - 5, Double(x) < right + 5 {
                    value -= 9
                }
                let grain = Double((x * 7919 + y * 104_729) % 7) / 2 - 1.5
                for channel in 0..<3 { pixels[(y * width + x) * 4 + channel] = UInt8(min(max(value + grain, 0), 255)) }
            }
        }
        let picture = try #require(ColourPicture(width: width, height: height, pixels: pixels))
        let page = try #require(PageLines.find(in: picture)?.corners)
        let places = page.points.map { (x: $0.x * 600, y: $0.y * 800) }
        // At the fold the paper reaches from 86 to 494. Nothing of it may be missing, and not much of the mat be there.
        func side(_ a: Int, _ b: Int, at y: Double) -> Double { places[a].x + (places[b].x - places[a].x) * (y - places[a].y) / (places[b].y - places[a].y) }
        #expect(side(0, 3, at: 330) < 90 && side(0, 3, at: 330) > 78)
        #expect(side(1, 2, at: 330) > 490 && side(1, 2, at: 330) < 502)
        #expect(abs(places[0].y - 170) < 8 && abs(places[1].y - 170) < 8)
        #expect(abs(places[2].y - 700) < 6 && abs(places[3].y - 700) < 6)
    }

    @Test func findsNothingWhereNothingLies() throws {
        #expect(PageLines.page(in: try picture(table: 200, sheet: nil, hasLetter: false)) == nil)
        #expect(ColourPicture(width: 10, height: 10, pixels: []) == nil)
    }
}

@Suite struct PageCornersTests {
    private let corners = PageCorners(
        topLeft: .init(x: 0.1, y: 0.2), topRight: .init(x: 0.7, y: 0.25), bottomRight: .init(x: 0.75, y: 0.9), bottomLeft: .init(x: 0.15, y: 0.85))

    @Test func turnsLikeThePicture() {
        let turned = corners.turned(quarters: 1)
        #expect(turned.topLeft.distance(to: .init(x: 0.15, y: 0.15)) < 1e-9)
        #expect(turned.ordered.distance(to: turned) < 1e-9)
        #expect(corners.turned(quarters: 3).turned(quarters: 1).distance(to: corners) < 1e-9)
    }

    @Test func namesTheCornersByTheirPlace() {
        let mixed = PageCorners(
            topLeft: corners.bottomRight, topRight: corners.bottomLeft, bottomRight: corners.topLeft, bottomLeft: corners.topRight)
        #expect(mixed.ordered == corners)
    }
}

private extension PageCorners.Point {
    func distance(to other: Self) -> Double { hypot(x - other.x, y - other.y) }
}

@Suite struct SamePageTests {
    private let page = ["Dein Abschlag für 2027", "wir haben deinen Verbrauch für das vergangene Jahr abgerechnet.", "Dein neuer Abschlag beträgt 104 Euro im Monat"]

    @Test func recognisesThePageDespiteSomeWrongLetters() {
        #expect(SamePage.isSame(page, ["Dein Abschlag fur 2027", "wir haben deinen Verbrauch für das vergangene Jahr abgerechnet", "Dein neuer Abschiag beträgt 104 Euro im Monat"]))
    }

    @Test func anotherPageOrHardlyAnyTextIsNotTheSame() {
        #expect(!SamePage.isSame(page, ["Dein Abschlag für 2027", "Bei Fragen hilft dir unser Kundenservice gern weiter, auch am Telefon und per Brief", "Viele Grüße Ahornstrom"]))
        #expect(!SamePage.isSame(["Seite 2"], ["Seite 2"]))
    }
}
