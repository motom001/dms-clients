import AblagoCore
@preconcurrency import AVFoundation
import SwiftUI

/// Leads through photographing one letter: watches, shoots, checks, asks again if the page cannot be read.
@Observable
final class CameraModel: Identifiable {
    enum State: Equatable { case starting, running, notAllowed, notWorking }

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
    var isAutomatic = true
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
    var isTorchOn = false { didSet { camera?.setTorch(isTorchOn) } }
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
        guard state == .running, !isShooting, !isPaused, doubtful == nil else { return }
        let time = ProcessInfo.processInfo.systemUptime
        let next = watch.look(sight.corners, at: time, isFocusing: sight.isFocusing, isDark: sight.isDark)
        outline = watch.outline
        if next == .shoot {
            if isAutomatic { Task { await shoot(byItself: true) } }
            return
        }
        // Without automatic, nothing is "in the box" just because it lay still.
        show(!isAutomatic && next == .next ? .ready : next, at: time)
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
        if choice.problem == nil { keep(choice) } else { doubtful = choice }
    }

    private func photograph() async throws -> [Data] {
        #if DEBUG
        if SampleLetter.isWanted { return SampleLetter.photos(number: pages.count) }
        #endif
        guard let camera else { throw Camera.Problem.notWorking }
        return try await camera.shoot(angle: angle)
    }

    private func keep(_ choice: PageWorkshop.Choice) {
        do {
            try desk.add(choice, to: scan)
            hint = .next
            lastWords = []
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
    @State private var showsPages = false
    @State private var asksToDiscard = false

    var body: some View {
        running
            .onChange(of: showsPages || asksToDiscard) { _, isCovered in model.isPaused = isCovered }
            .sheet(isPresented: $showsPages) { ScanPagesView(desk: model.desk, scan: model.scan) }
            .confirmationDialog("camera.discard.ask", isPresented: $asksToDiscard, titleVisibility: .visible) {
                Button("camera.discard", role: .destructive) { done(false) }
                Button("camera.discard.not", role: .cancel) {}
            }
    }

    /// The camera runs as long as the screen is in front.
    private var running: some View {
        announced
            .task { await model.start() }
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
            .onChange(of: model.pages.count) { before, now in if now > before { say("camera.pages \(now)") } }
            .onChange(of: model.isKnown) { _, isKnown in if isKnown { say("camera.known") } }
            .onChange(of: model.hint) { _, hint in if model.state == .running { say(text(hint)) } }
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
                if let doubtful = model.doubtful { doubt(doubtful) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
            }
            Toggle("camera.automatic", isOn: $model.isAutomatic).toggleStyle(.button)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    @ViewBuilder private var viewfinder: some View {
        switch model.state {
        case .starting, .notAllowed, .notWorking: CameraProblem(state: model.state)
        case .running:
            ZStack(alignment: .bottom) {
                #if DEBUG
                if SampleLetter.isWanted { SampleLetter.preview }
                #endif
                if let camera = model.camera {
                    Viewfinder(
                        session: camera.session, device: camera.device, outline: model.outline, turned: { model.angle = $0 })
                        .accessibilityElement()
                        .accessibilityLabel(Text("camera.viewfinder"))
                }
                if model.doubtful == nil {
                    Text(model.failed ? "camera.failed" : model.isKnown ? "camera.known" : text(model.hint))
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16).padding(.vertical, 9)
                        .background(.black.opacity(0.65), in: .capsule)
                        .foregroundStyle(.white)
                        .padding(.bottom, 14)
                        .accessibilityIdentifier("hint")
                }
            }
        }
    }

    private func text(_ hint: ShutterWatch.Hint) -> LocalizedStringResource {
        switch hint {
        case .search: "camera.hint.search"
        case .closer: "camera.hint.closer"
        case .farther: "camera.hint.farther"
        case .straight: "camera.hint.straight"
        case .light: "camera.hint.light"
        case .hold: "camera.hint.hold"
        case .ready, .shoot: "camera.hint.ready"
        case .next: "camera.hint.next"
        }
    }

    private func doubt(_ choice: PageWorkshop.Choice) -> some View {
        VStack(spacing: 14) {
            Label(
                choice.problem == .dark ? "camera.doubt.dark" : "camera.doubt.blurred",
                systemImage: choice.problem == .dark ? "moon" : "eye.slash"
            )
            .font(.title3.bold())
            Text(choice.problem == .dark ? "camera.doubt.dark.text" : "camera.doubt.blurred.text")
                .font(.subheadline).multilineTextAlignment(.center)
            Button("camera.again") { model.tryAgain() }.buttonStyle(MainButtonStyle())
            Button("camera.keep") { model.keepAnyway() }.frame(minHeight: 44)
        }
        .padding(20)
        .frame(maxWidth: 360)
        .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 20))
        .padding(20)
        .accessibilityAddTraits(.isModal)
    }

    private var bottom: some View {
        HStack {
            Group {
                if let last = model.pages.last {
                    Button { showsPages = true } label: {
                        PagePicture(desk: model.desk, page: last)
                            .frame(width: 48, height: 64)
                            .clipShape(.rect(cornerRadius: 6))
                            .overlay(alignment: .topTrailing) {
                                Text(verbatim: "\(model.pages.count)").font(.footnote.bold())
                                    .padding(6).background(Theme.leaf, in: .circle).foregroundStyle(.black).offset(x: 10, y: -10)
                            }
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
            Button("action.done") { done(true) }
                .font(.headline)
                .frame(minHeight: 44)
                .disabled(model.pages.isEmpty || model.isShooting || model.doubtful != nil)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityIdentifier("finish")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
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
