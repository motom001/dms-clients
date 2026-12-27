import AblagoCore
@preconcurrency import AVFoundation
import CoreImage
import Vision

/// What the camera sees right now.
nonisolated struct Sight: Sendable {
    /// In the coordinates of the sensor, as `AVCaptureVideoPreviewLayer` converts them.
    let corners: PageCorners?
    /// All four edges of the page can be told from what lies around it.
    let isSure: Bool
    /// When the camera saw it, in the time of `systemUptime`.
    let time: Double
    let isFocusing: Bool
    let isDark: Bool
}

/// The camera for letters. Reports several times a second where the page lies, and takes several pictures at once, so
/// that the sharpest can win. Everything about the session happens on `queue`.
nonisolated final class Camera: NSObject, @unchecked Sendable {
    enum Problem: Error { case notAllowed, notWorking }

    static var isAvailable: Bool { AVCaptureDevice.default(for: .video) != nil }
    /// Two are often equally shaken, more than three keep the person waiting.
    private static let burst = 3
    /// Below this brightness (exposure value at ISO 100) the exposure gets so long that hands shake: a lamp far away.
    private static let darkest = 3.5
    /// Long side of the live picture when looking for edges: small, so that the frame stays quick.
    private static let lookSide: CGFloat = 500

    let session = AVCaptureSession()
    private(set) var device: AVCaptureDevice?
    private let queue = DispatchQueue(label: "app.ablago.camera")
    private let frames = DispatchQueue(label: "app.ablago.camera.frames")
    private let photos = AVCapturePhotoOutput()
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var shots: [Int64: Shot] = [:]
    private var lastLook = 0.0
    /// What a closer look has found, if it was sure.
    private var close: (corners: PageCorners?, time: Double) = (nil, 0)
    private let seen: @Sendable (Sight) -> Void

    init(seen: @escaping @Sendable (Sight) -> Void) { self.seen = seen }

    func start() async throws {
        guard await AVCaptureDevice.requestAccess(for: .video) else { throw Problem.notAllowed }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            queue.async {
                do {
                    if self.device == nil { try self.setUp() }
                    self.session.startRunning()
                    done.resume()
                } catch {
                    done.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
    }

    func setTorch(_ on: Bool) {
        queue.async {
            guard let device = self.device, device.hasTorch, (try? device.lockForConfiguration()) != nil else { return }
            // Half the light: enough for paper this close, and it does not glare.
            if on { try? device.setTorchModeOn(level: 0.5) } else { device.torchMode = .off }
            device.unlockForConfiguration()
        }
    }

    /// The pictures of one press as JPEGs. `angle` turns them the way the preview is turned.
    func shoot(angle: CGFloat) async throws -> [Data] {
        try await withCheckedThrowingContinuation { done in
            queue.async {
                guard self.session.isRunning, let connection = self.photos.connection(with: .video), connection.isActive else {
                    done.resume(throwing: Problem.notWorking)
                    return
                }
                if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
                let settings = self.settings()
                let id = settings.uniqueID
                let shot = Shot { result in
                    self.queue.async { self.shots[id] = nil }
                    done.resume(with: result)
                }
                self.shots[id] = shot
                self.photos.capturePhoto(with: settings, delegate: shot)
            }
        }
    }

    private func settings() -> AVCapturePhotoSettings {
        let format: [String: Any] = [AVVideoCodecKey: AVVideoCodecType.jpeg]
        let count = min(Self.burst, photos.maxBracketedCapturePhotoCount)
        guard count > 1 else { return AVCapturePhotoSettings(format: format) }
        // The same exposure every time: it is about sharpness.
        let settings = AVCapturePhotoBracketSettings(
            rawPixelFormatType: 0, processedFormat: format,
            bracketedSettings: (0..<count).map { _ in
                AVCaptureAutoExposureBracketedStillImageSettings.autoExposureSettings(exposureTargetBias: 0)
            })
        settings.isLensStabilizationEnabled = photos.isLensStabilizationDuringBracketedCaptureSupported
        return settings
    }

    private func setUp() throws {
        // The devices with several lenses change to the one for close things by themselves.
        let found = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInTripleCamera, .builtInDualWideCamera, .builtInWideAngleCamera], mediaType: .video, position: .back)
        guard let device = found.devices.first ?? AVCaptureDevice.default(for: .video) else { throw Problem.notWorking }
        let input = try AVCaptureDeviceInput(device: device)
        let video = AVCaptureVideoDataOutput()
        video.alwaysDiscardsLateVideoFrames = true
        video.setSampleBufferDelegate(self, queue: frames)

        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        guard session.canAddInput(input) else { throw Problem.notWorking }
        session.addInput(input)
        guard session.canAddOutput(photos), session.canAddOutput(video) else {
            session.removeInput(input)
            throw Problem.notWorking
        }
        session.addOutput(photos)
        session.addOutput(video)

        try device.lockForConfiguration()
        // Such a device starts with the ultra-wide lens. The normal one distorts less.
        if let normal = device.virtualDeviceSwitchOverVideoZoomFactors.first { device.videoZoomFactor = CGFloat(truncating: normal) }
        if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        if device.isAutoFocusRangeRestrictionSupported { device.autoFocusRangeRestriction = .near }
        if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        device.unlockForConfiguration()
        self.device = device
    }

    private var isDark: Bool {
        guard let device, device.torchMode != .on else { return false }
        let seconds = device.exposureDuration.seconds, aperture = Double(device.lensAperture), iso = Double(device.iso)
        guard seconds > 0, aperture > 0, iso > 0 else { return false }
        return log2(aperture * aperture / seconds) - log2(iso / 100) < Self.darkest
    }
}

nonisolated extension Camera: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastLook > 0.06, let picture = CMSampleBufferGetImageBuffer(buffer) else { return }
        lastLook = now
        let small = SmallPicture(CIImage(cvPixelBuffer: picture), longSide: Self.lookSide, context)
        let found = small?.colour.flatMap(PageLines.find)
        var corners = found?.corners, isSure = found?.isSure ?? false
        if !isSure { closer(picture, at: now, &corners, &isSure) }
        if corners == nil {
            corners = PageFinder.corners(VNImageRequestHandler(cvPixelBuffer: picture, orientation: .up))
            if let corners, let grey = small?.grey { isSure = PageEdge.isSure(corners, in: grey) }
        }
        seen(Sight(corners: corners?.ordered, isSure: isSure, time: now, isFocusing: device?.isAdjustingFocus ?? false, isDark: isDark))
    }

    /// White paper on something white: a larger picture shows more, but takes longer. So it is asked now and then, and its
    /// answer counts for a moment as long as the page lies still.
    private func closer(_ picture: CVPixelBuffer, at now: Double, _ corners: inout PageCorners?, _ isSure: inout Bool) {
        if now - close.time > 0.5 {
            let large = SmallPicture(CIImage(cvPixelBuffer: picture), longSide: CGFloat(PageLines.longSide), context)
            close = (large?.colour.flatMap(PageLines.page), now)
        }
        guard let sure = close.corners, now - close.time < 1.2 else { return }
        if close.time == now || corners.map({ $0.distance(to: sure) < 0.04 }) ?? false { (corners, isSure) = (sure, true) }
    }
}

/// Collects the pictures of one press. The photo output calls it from one queue, one call after the other.
private nonisolated final class Shot: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private var pictures: [Data] = []
    private let done: @Sendable (Result<[Data], any Error>) -> Void

    init(done: @escaping @Sendable (Result<[Data], any Error>) -> Void) { self.done = done }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: (any Error)?) {
        if error == nil, let data = photo.fileDataRepresentation() { pictures.append(data) }
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput, didFinishCaptureFor settings: AVCaptureResolvedPhotoSettings, error: (any Error)?
    ) {
        done(pictures.isEmpty ? .failure(error ?? Camera.Problem.notWorking) : .success(pictures))
    }
}

/// Where the page lies in a picture.
nonisolated enum PageFinder {
    static func corners(_ handler: VNImageRequestHandler) -> PageCorners? {
        let request = VNDetectDocumentSegmentationRequest()
        guard (try? handler.perform([request])) != nil, let page = request.results?.first, page.confidence > 0.5 else { return nil }
        let corners = corners(page)
        return corners.area > 0.03 ? corners : nil
    }

    /// Everything with four corners, the likeliest first. Slower and easily fooled, only as a second opinion.
    static func rectangles(_ handler: VNImageRequestHandler) -> [PageCorners] {
        let request = VNDetectRectanglesRequest()
        request.maximumObservations = 4
        request.minimumAspectRatio = 0.2
        request.minimumSize = 0.25
        request.quadratureTolerance = 30
        guard (try? handler.perform([request])) != nil else { return [] }
        return (request.results ?? []).map(corners)
    }

    private static func corners(_ page: VNRectangleObservation) -> PageCorners {
        // Vision counts from the bottom.
        func point(_ place: CGPoint) -> PageCorners.Point { .init(x: place.x, y: 1 - place.y) }
        return PageCorners(
            topLeft: point(page.topLeft), topRight: point(page.topRight),
            bottomRight: point(page.bottomRight), bottomLeft: point(page.bottomLeft))
    }
}
