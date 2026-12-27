import AblagoCore
@preconcurrency import AVFoundation
import SwiftUI

/// Leads through photographing one letter: watches, shoots, checks, asks again if the page cannot be read.
@Observable
final class CameraModel: Identifiable {
    enum State: Equatable { case starting, running, notAllowed, notWorking }
    /// `document` finds the page and takes it by itself, `photo` takes the whole picture when the button is pressed.
    enum Mode: CaseIterable { case document, photo }
    /// Whether the camera shoots by itself. Kept on this iPhone only, on as long as nobody has said anything.
    static let byItselfKey = "shootsByItself"

    let desk: ScanDesk
    let scan: UUID
    private(set) var state = State.starting
    private(set) var hint = ShutterWatch.Hint.search
    private(set) var outline: PageCorners?
    /// This page is already in the letter, so it was not taken again by itself.
    private(set) var isKnown = false
    private(set) var isShooting = false
    /// A page that is hard to read; the person decides.
    private(set) var doubtful: PageWorkshop.Choice?
    private(set) var failed = false
    /// This page came in a moment ago.
    private(set) var isFresh = false
    var mode = Mode.document {
        didSet {
            guard mode != oldValue else { return }
            watch.back()
            outline = nil
            isKnown = false
            failed = false
            hint = .search
        }
    }
    /// The person wants to press the button for the next page.
    private(set) var isByHand = false
    var isAutomatic: Bool {
        mode == .document && !isByHand && UserDefaults.standard.object(forKey: Self.byItselfKey) as? Bool ?? true
    }
    /// Too dark, and the lamp of the iPhone could help.
    var needsLight: Bool { mode == .document && hint == .light && hasTorch && !isTorchOn && !isByHand && doubtful == nil }
    /// Something lies over the live picture: nothing happens by itself meanwhile.
    var isPaused = false {
        didSet {
            guard isPaused != oldValue else { return }
            if isPaused {
                countBefore = pages.count
            } else if pages.count < countBefore {
                watch.again()
                lastWords = []
            } else {
                watch.back()
            }
            outline = nil
        }
    }
    var hasTorch: Bool { camera?.device?.hasTorch ?? false }
    var isTorchOn = false { didSet { if isTorchOn != oldValue { camera?.setTorch(isTorchOn) } } }
    /// How the preview is turned; the photo gets the same.
    var angle: CGFloat = 90

    private(set) var camera: Camera?
    private var watch = ShutterWatch()
    private var countBefore = 0
    /// What the text on the last page says, to recognise it.
    private var lastWords: [String] = []
    private var nextHint: (hint: ShutterWatch.Hint, since: Double)?

    init(desk: ScanDesk, scan: UUID) {
        self.desk = desk
        self.scan = scan
    }

    var pages: [Scan.Page] { desk.scan(scan)?.pages ?? [] }

    func start() async {
        #if DEBUG
        if SampleLetter.isWanted {
            state = .running
            return
        }
        #endif
        guard camera == nil else {
            try? await camera?.start()
            return
        }
        let camera = Camera { [weak self] sight in Task { @MainActor in self?.look(sight) } }
        do {
            try await camera.start()
            self.camera = camera
            state = .running
        } catch Camera.Problem.notAllowed {
            state = .notAllowed
        } catch {
            state = .notWorking
        }
    }

    func stop() {
        isTorchOn = false
        camera?.stop()
    }

    private func look(_ sight: Sight) {
        guard state == .running, mode == .document, !isPaused, doubtful == nil else { return }
        let time = ProcessInfo.processInfo.systemUptime
        let next = watch.look(
            sight.corners, at: sight.time, now: time, isFocusing: sight.isFocusing, isDark: sight.isDark, isSure: sight.isSure,
            isBusy: isShooting)
        outline = watch.outline
        // Meanwhile only the frame follows the page.
        if isShooting { return }
        if next == .shoot {
            if isAutomatic { Task { await shoot(byItself: true) } }
            return
        }
        // Pressing by hand, nothing is "in the box" just because it lay still, and the edges matter less.
        show(!isAutomatic && (next == .next && !isFresh || next == .edge) ? .ready : next, at: time)
    }

    /// A hint stays until another one has held for a moment, otherwise nobody can read them.
    private func show(_ next: ShutterWatch.Hint, at time: Double) {
        guard next != hint else {
            nextHint = nil
            return
        }
        if nextHint?.hint != next { nextHint = (next, time) }
        guard let since = nextHint?.since, time - since >= 0.4 else { return }
        hint = next
        nextHint = nil
        if next != .next { isKnown = false }
    }

    func press() async {
        watch.pressed()
        await shoot(byItself: false)
    }

    private func shoot(byItself: Bool) async {
        guard !isShooting, !isPaused, doubtful == nil else { return }
        isShooting = true
        failed = false
        isKnown = false
        defer { isShooting = false }
        if mode == .photo {
            guard let photos = try? await photograph(), let choice = await PageWorkshop.shared.choosePhoto(from: photos) else {
                failed = true
                return
            }
            keep(choice, isPhoto: true)
            return
        }
        // Where the page lay just now, turned like the photo.
        let place = watch.outline?.ordered.turned(quarters: Int((angle / 90).rounded()))
        guard let photos = try? await photograph(), let choice = await PageWorkshop.shared.choose(from: photos, expected: place) else {
            failed = true
            watch.again()
            return
        }
        if byItself, !pages.isEmpty, !lastWords.isEmpty {
            // Looking away and back again makes no new page. Whoever wants it twice presses the button.
            if SamePage.isSame(await PageWorkshop.shared.words(on: choice), lastWords) {
                isKnown = true
                hint = .next
                return
            }
        }
        if choice.problem == nil {
            keep(choice)
        } else {
            doubtful = choice
            outline = nil
        }
    }

    private func photograph() async throws -> [Data] {
        #if DEBUG
        if SampleLetter.isWanted { return SampleLetter.photos(number: pages.count) }
        #endif
        guard let camera else { throw Camera.Problem.notWorking }
        return try await camera.shoot(angle: angle)
    }

    private func keep(_ choice: PageWorkshop.Choice, isPhoto: Bool = false) {
        do {
            try desk.add(choice, to: scan, isPhoto: isPhoto)
            hint = .next
            isByHand = false
            isFresh = true
            Task {
                try? await Task.sleep(for: .seconds(1.6))
                isFresh = false
            }
            lastWords = []
            if isPhoto { return }
            Task { lastWords = await PageWorkshop.shared.words(on: choice) }
        } catch {
            failed = true
            watch.again()
        }
    }

    func keepAnyway() {
        if let doubtful { keep(doubtful) }
        doubtful = nil
    }

    func byHand() { isByHand = true }

    func tryAgain() {
        doubtful = nil
        watch.again()
    }
}

struct CameraScreen: View {
    @State var model: CameraModel
    /// true: the letter is complete.
    let done: (Bool) -> Void
    @Environment(\.scenePhase) private var phase
    @Environment(Session.self) private var session
    @State private var showsPages = false
    @State private var asksToDiscard = false
    @State private var showsFoldTip = FoldTip.isDue
    @State private var isComplete = false

    var body: some View {
        running
            .onChange(of: showsPages || asksToDiscard) { _, isCovered in model.isPaused = isCovered }
            .fullScreenCover(isPresented: $showsPages, onDismiss: { if isComplete { done(true) } }) {
                ScanPagesView(desk: model.desk, scan: model.scan) {
                    isComplete = true
                    showsPages = false
                }
            }
            .confirmationDialog("camera.discard.ask", isPresented: $asksToDiscard, titleVisibility: .visible) {
                Button("camera.discard", role: .destructive) { done(false) }
                Button("camera.discard.not", role: .cancel) {}
            }
    }

    /// The camera runs as long as the screen is in front.
    private var running: some View {
        announced
            .task { await model.start() }
            .task(id: session.outbox.isOnline) { await session.checkConnection() }
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear {
                UIApplication.shared.isIdleTimerDisabled = false
                model.stop()
            }
            .onChange(of: phase) { _, phase in
                if phase == .active { Task { await model.start() } }
                if phase == .background { model.stop() }
            }
    }

    /// Everything that happens by itself can also be heard and felt.
    private var announced: some View {
        layout
            .onChange(of: model.pages.count) { before, now in
                if now > before { say("camera.pages \(now)") }
                if showsFoldTip { foldTipSeen() }
            }
            .onChange(of: model.isKnown) { _, isKnown in if isKnown { say("camera.known") } }
            .onChange(of: model.hint) { if model.state == .running { say(message) } }
            .sensoryFeedback(.success, trigger: model.pages.count) { before, now in now > before }
            .sensoryFeedback(.warning, trigger: model.doubtful != nil) { _, isDoubtful in isDoubtful }
    }

    private func say(_ text: LocalizedStringResource) {
        AccessibilityNotification.Announcement(String(localized: text)).post()
    }

    private var layout: some View {
        VStack(spacing: 0) {
            top
            ZStack {
                viewfinder
                if let doubtful = model.doubtful {
                    doubt(doubtful)
                } else if model.needsLight {
                    moreLight
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            modes
            bottom
        }
        .background(.black)
        .environment(\.colorScheme, .dark)
        .tint(.white)
        .statusBarHidden()
    }

    private var top: some View {
        HStack {
            Button("action.cancel") { if model.pages.isEmpty { done(false) } else { asksToDiscard = true } }
                .frame(minHeight: 44)
            Spacer()
            if model.hasTorch {
                Toggle(isOn: $model.isTorchOn) {
                    Label("camera.torch", systemImage: model.isTorchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                        .labelStyle(.iconOnly).frame(minWidth: 32, minHeight: 32)
                }
                .toggleStyle(.button)
                .tint(model.isTorchOn ? Color.yellow : Color.white)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    @ViewBuilder private var viewfinder: some View {
        switch model.state {
        case .starting, .notAllowed, .notWorking: CameraProblem(state: model.state)
        case .running:
            ZStack {
                #if DEBUG
                if SampleLetter.isWanted { SampleLetter.preview }
                #endif
                if let camera = model.camera {
                    Viewfinder(
                        session: camera.session, device: camera.device, outline: model.outline, turned: { model.angle = $0 })
                        .accessibilityElement()
                        .accessibilityLabel(Text("camera.viewfinder"))
                }
                // As large as the live picture, so that everything lies on it and not half on the black around it.
                Color.clear
                    .aspectRatio(isUpright ? 3 / 4 : 4 / 3, contentMode: .fit)
                    .overlay(alignment: .bottom) { if model.doubtful == nil, !model.needsLight { hint } }
                    .overlay(alignment: .top) {
                        VStack(spacing: 0) {
                            if session.isUnreachable { offline }
                            if showsFoldTip, model.pages.isEmpty, model.doubtful == nil, !model.needsLight { foldTip }
                        }
                    }
                    .frame(maxHeight: .infinity)
            }
        }
    }

    private var isUpright: Bool { Int(model.angle.rounded()) % 180 != 0 }

    private var hint: some View {
        Text(message)
            .font(.headline)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(.black.opacity(0.65), in: .rect(cornerRadius: 20))
            .foregroundStyle(.white)
            .padding(14)
            .accessibilityIdentifier("hint")
    }

    /// Photographing works all the same.
    private var offline: some View {
        Label("camera.offline", systemImage: "wifi.slash")
            .font(.footnote)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.black.opacity(0.6), in: .rect(cornerRadius: 12))
            .foregroundStyle(.white)
            .padding([.horizontal, .top], 12)
            .onAppear { say("camera.offline") }
    }

    /// Before the first letter, once: folds are what makes pages hard to read, as long as the app does not flatten them.
    private var foldTip: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("camera.fold", systemImage: "envelope.open").font(.headline)
            Text("camera.fold.text").font(.subheadline)
            Button("camera.fold.ok") { foldTipSeen() }
                .font(.subheadline.bold())
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
                .accessibilityIdentifier("foldTip")
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .background(.black.opacity(0.75), in: .rect(cornerRadius: 16))
        .foregroundStyle(.white)
        .padding(12)
        .onAppear { say("camera.fold.said") }
        .transition(.opacity)
    }

    private func foldTipSeen() {
        FoldTip.seen()
        withAnimation { showsFoldTip = false }
    }

    private var message: LocalizedStringResource {
        if model.failed { return "camera.failed" }
        if model.isFresh { return "camera.taken" }
        if model.mode == .photo { return "camera.hint.photo" }
        if model.isKnown { return "camera.known" }
        if model.hint == .light, model.isByHand { return "camera.hint.press" }
        return switch model.hint {
        case .search: "camera.hint.search"
        case .closer: "camera.hint.closer"
        case .farther: "camera.hint.farther"
        case .straight: "camera.hint.straight"
        case .light: "camera.hint.light"
        case .hold: "camera.hint.hold"
        case .edge: "camera.hint.edge"
        case .ready, .shoot: model.isAutomatic ? "camera.hint.ready" : "camera.hint.press"
        case .next: "camera.hint.next"
        }
    }

    /// Below the live picture: what is being photographed.
    private var modes: some View {
        HStack(spacing: 8) {
            ForEach(CameraModel.Mode.allCases, id: \.self) { mode in
                let isOn = model.mode == mode
                Button(mode == .document ? "camera.mode.document" : "camera.mode.photo") { model.mode = mode }
                    .font(.subheadline.weight(isOn ? .semibold : .regular))
                    .padding(.horizontal, 14).padding(.vertical, 5)
                    .foregroundStyle(isOn ? Color.black : Color.white)
                    .background(isOn ? Color.white : Color.clear, in: .capsule)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .disabled(model.isShooting || model.doubtful != nil)
        .padding(.top, 4)
    }

    private var moreLight: some View {
        panel {
            Text("camera.light").font(.headline)
            HStack(spacing: 10) {
                Button { model.isTorchOn = true } label: { Label("camera.light.on", systemImage: "flashlight.on.fill") }
                    .buttonStyle(PanelButtonStyle(isMain: true))
                Button("camera.light.press") { model.byHand() }.buttonStyle(PanelButtonStyle(isMain: false))
            }
        }
    }

    /// A question at the bottom of the live picture, so that the page remains to be seen.
    private func panel(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 10, content: content)
            .foregroundStyle(.white)
            .padding(16)
            .frame(maxWidth: 420)
            .background(.black.opacity(0.8), in: .rect(cornerRadius: 18))
            .padding(16)
            .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private func doubt(_ choice: PageWorkshop.Choice) -> some View {
        let number = model.pages.count + 1
        return panel {
            Text(choice.problem == .dark ? "camera.doubt.dark \(number)" : "camera.doubt.blurred \(number)").font(.headline)
            Text(choice.problem == .dark ? "camera.doubt.dark.text" : "camera.doubt.blurred.text")
                .font(.subheadline).multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button("camera.again") { model.tryAgain() }.buttonStyle(PanelButtonStyle(isMain: true))
                Button("camera.keep") { model.keepAnyway() }.buttonStyle(PanelButtonStyle(isMain: false))
            }
        }
        .accessibilityAddTraits(.isModal)
    }

    private var bottom: some View {
        HStack {
            // Keeps its place without a page too, so that the shutter stays in the middle.
            ZStack(alignment: .leading) {
                if let last = model.pages.last {
                    Button { showsPages = true } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            PagePicture(desk: model.desk, page: last)
                                .frame(width: 42, height: 56)
                                .clipShape(.rect(cornerRadius: 4))
                            Text("arrival.pages \(model.pages.count)").font(.caption2)
                            if model.pages.contains(where: { !$0.isReady }) { Text("camera.working").font(.caption2) }
                        }
                        .multilineTextAlignment(.leading)
                    }
                    .accessibilityLabel(Text("camera.pages \(model.pages.count)"))
                    .accessibilityIdentifier("pages")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { Task { await model.press() } } label: {
                ZStack {
                    Circle().strokeBorder(.white, lineWidth: 4)
                    Circle().fill(.white).padding(8).opacity(model.isShooting ? 0.3 : 1)
                    if model.isShooting { ProgressView() }
                }
                .frame(width: 72, height: 72)
            }
            .disabled(model.isShooting || model.state != .running || model.doubtful != nil)
            .accessibilityLabel(Text("camera.shoot"))
            .accessibilityIdentifier("shoot")
            Button("action.done") { showsPages = true }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.122, green: 0.306, blue: 0.475))
                .font(.headline)
                .frame(minHeight: 44)
                .opacity(model.pages.isEmpty ? 0 : 1)
                .disabled(model.pages.isEmpty || model.isShooting || model.doubtful != nil)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityIdentifier("finish")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }
}

/// The two answers in a question over the live picture.
private struct PanelButtonStyle: ButtonStyle {
    let isMain: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.horizontal, 8)
            .foregroundStyle(isMain ? Color.black : Color.white)
            .background(isMain ? Color.white : Color(white: 0.28), in: .rect(cornerRadius: 12))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// Instead of the live picture, as long as there is none.
struct CameraProblem: View {
    let state: CameraModel.State
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch state {
        case .starting, .running: ProgressView()
        case .notAllowed:
            ContentUnavailableView {
                Label("camera.notAllowed", systemImage: "camera")
            } description: {
                Text("camera.notAllowed.text")
            } actions: {
                Button("camera.settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
            }
        case .notWorking:
            ContentUnavailableView {
                Label("camera.notWorking", systemImage: "camera")
            } description: {
                Text("camera.notWorking.text")
            }
        }
    }
}

/// The live picture, with a frame around the page if there is one.
struct Viewfinder: UIViewRepresentable {
    let session: AVCaptureSession
    let device: AVCaptureDevice?
    /// true: fills the whole view and cuts off the edges.
    var fills = false
    var outline: PageCorners?
    var turned: @MainActor (CGFloat) -> Void = { _ in }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.show(session, device: device, fills: fills, turned: turned)
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) { view.outline = outline }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        private var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        private let frameLayer = CAShapeLayer()
        private var rotation: AVCaptureDevice.RotationCoordinator?
        private var watching: NSKeyValueObservation?

        var outline: PageCorners? { didSet { if outline != oldValue { draw() } } }

        func show(_ session: AVCaptureSession, device: AVCaptureDevice?, fills: Bool, turned: @escaping @MainActor (CGFloat) -> Void) {
            preview.session = session
            preview.videoGravity = fills ? .resizeAspectFill : .resizeAspect
            frameLayer.strokeColor = UIColor(Theme.leaf).cgColor
            frameLayer.fillColor = UIColor(Theme.leaf).withAlphaComponent(0.18).cgColor
            frameLayer.lineWidth = 3
            frameLayer.lineJoin = .round
            layer.addSublayer(frameLayer)
            guard let device else { return }
            let rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview)
            self.rotation = rotation
            watching = rotation.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor in
                    guard let self, let angle = self.rotation?.videoRotationAngleForHorizonLevelPreview else { return }
                    if let connection = self.preview.connection, connection.isVideoRotationAngleSupported(angle) {
                        connection.videoRotationAngle = angle
                    }
                    turned(angle)
                }
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            draw()
        }

        private func draw() {
            guard let outline else {
                frameLayer.path = nil
                return
            }
            let path = UIBezierPath()
            for (index, point) in outline.points.enumerated() {
                let place = preview.layerPointConverted(fromCaptureDevicePoint: CGPoint(x: point.x, y: point.y))
                if index == 0 { path.move(to: place) } else { path.addLine(to: place) }
            }
            path.close()
            frameLayer.path = path.cgPath
        }
    }
}

/// Whether the tip on folded letters is still to come. Kept on this iPhone only.
enum FoldTip {
    static let key = "foldTip"
    static var isDue: Bool { !UserDefaults.standard.bool(forKey: key) }
    static func seen() { UserDefaults.standard.set(true, forKey: key) }
}
