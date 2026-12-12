import AVFoundation
import CoreImage
import UIKit

extension CameraEngine {
    // MARK: photo

    func capturePhoto() {
        guard !capturing, !isRecording else { return }
        capturing = true
        let look = lookID
        let heif = useHEIF
        if isDemo {
            captureDemo(look: look, heif: heif)
            return
        }
        let flashMode = flash
        let raw = rawEnabled
        let suppress = soundsOn
        // build 58: the angle follows how the phone is held (portrait is certain for both cameras); the
        // coordinator only settles sideways / flat (selfie held upright came out landscape in build 57)
        // build 61: VISTAMP's angle table (selfie upright at 0, back at 90), from how the phone is held
        let front = device?.position == .front
        let angle = CaptureAngle.capture(orientation: UIDevice.current.orientation, front: front, mirrored: front && mirrorFrontPhotos)
        sessionQueue.async {
            let settings = self.makeSettings(flash: flashMode, raw: raw, heif: heif, suppressSound: suppress)
            if let c = self.photoOutput.connection(with: .video) {
                // mirror first, then the rotation for how the phone is held (portrait or sideways):
                // the saved photo stands upright and matches the selfie preview
                if c.isVideoMirroringSupported {
                    c.automaticallyAdjustsVideoMirroring = false
                    c.isVideoMirrored = self.device?.position == .front && self.mirrorFrontPhotos
                }
                if c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
            }
            let id = settings.uniqueID
            let delegate = PhotoCaptureDelegate(lookID: look, heif: heif, processor: self.processor)
            delegate.angle = angle
            delegate.front = front
            delegate.willCapture = { [weak self] in
                DispatchQueue.main.async { self?.onShutterFired?() }
            }
            delegate.completion = { [weak self] media in
                guard let self else { return }
                self.sessionQueue.async { self.inFlight[id] = nil }
                DispatchQueue.main.async {
                    self.capturing = false
                    if let m = media { self.onCaptured?(m) }
                }
            }
            self.inFlight[id] = delegate
            self.photoOutput.capturePhoto(with: settings, delegate: delegate)
        }
    }

    private func makeSettings(flash: AVCaptureDevice.FlashMode, raw: Bool, heif: Bool, suppressSound: Bool) -> AVCapturePhotoSettings {
        let codec: AVVideoCodecType = (heif && photoOutput.availablePhotoCodecTypes.contains(.hevc)) ? .hevc : .jpeg
        var settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: codec])
        if raw {
            let types = photoOutput.availableRawPhotoPixelFormatTypes
            let pro = types.first(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) })
            let bayer = types.first(where: { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) })
            if let fmt = (photoOutput.isAppleProRAWEnabled ? pro : nil) ?? bayer ?? pro {
                settings = AVCapturePhotoSettings(rawPixelFormatType: fmt, processedFormat: [AVVideoCodecKey: codec])
            }
        }
        if photoOutput.supportedFlashModes.contains(flash) { settings.flashMode = flash }
        settings.maxPhotoDimensions = photoOutput.maxPhotoDimensions
        if settings.rawPhotoPixelFormatType == 0 {
            settings.photoQualityPrioritization = smartHDR ? .quality : .balanced
        }
        if suppressSound, photoOutput.isShutterSoundSuppressionSupported {
            settings.isShutterSoundSuppressionEnabled = true
        }
        return settings
    }

    private func captureDemo(look: String, heif: Bool) {
        onShutterFired?()
        let proc = processor
        let src = demo
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var media: CapturedMedia?
            if let jpeg = src?.stillJPEG(context: proc.stillContext) {
                let data = proc.renderStill(data: jpeg, lookID: look, heif: heif) ?? jpeg
                media = CapturedMedia(kind: .photo, data: data, fileURL: nil, rawURL: nil,
                                      fileExtension: heif ? "heic" : "jpg", lookID: look,
                                      thumbnail: FrameProcessor.thumbnail(from: data))
            }
            DispatchQueue.main.async {
                self?.capturing = false
                if let m = media { self?.onCaptured?(m) }
            }
        }
    }

    // MARK: video

    func toggleRecording() {
        if isRecording { stopRecording() } else { startRecording() }
    }

    private func startRecording() {
        guard mode == .video, !isRecording else { return }
        // build 61: the frames arrive at the camera's delivery angle (selfie 0, back 90), mirrored for the selfie
        // camera; the file is turned by what the phone's pose adds to that
        let front = device?.position == .front
        let angle = CaptureAngle.capture(orientation: UIDevice.current.orientation, front: front, mirrored: front)
        let rad = CGFloat((angle - CaptureAngle.delivery(front: front)) * .pi / 180)
        let audio: [String: Any]? = (isDemo || audioInput == nil) ? nil
            : audioOutput.recommendedAudioSettingsForAssetWriter(writingTo: .mov) as? [String: Any]
        let rec = Recorder(context: processor.context, transform: CGAffineTransform(rotationAngle: rad), audioSettings: audio)
        // build 54: low storage (before the first frame or while recording) or a failed file ends the recording
        // cleanly, keeping what was recorded; the app says why
        rec.onAutoStop = { [weak self] reason, hadFrames in
            DispatchQueue.main.async {
                guard let self, self.isRecording else { return }
                self.toggleRecording()
                NotificationCenter.default.post(name: Recorder.autoStopped, object: nil, userInfo: ["reason": reason.rawValue, "kept": hadFrames])
            }
        }
        dataQueue.async { self.recorder = rec }
        isRecording = true
        recordSeconds = 0
        recordTimer?.invalidate()
        recordTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.recordSeconds += 1
        }
    }

    private func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        recordTimer?.invalidate()
        let look = lookID
        dataQueue.async {
            guard let rec = self.recorder else { return }
            self.recorder = nil
            rec.finish { url in
                guard let url else { return }
                let thumb = Recorder.thumbnail(for: url)
                let media = CapturedMedia(kind: .video, data: nil, fileURL: url, rawURL: nil,
                                          fileExtension: "mov", lookID: look, thumbnail: thumb)
                DispatchQueue.main.async { self.onCaptured?(media) }
            }
        }
    }
}

/// One still capture: keeps the processed photo, the optional RAW file, then bakes the look.
final class PhotoCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    let lookID: String
    let heif: Bool
    let processor: FrameProcessor
    var willCapture: (() -> Void)?
    var completion: ((CapturedMedia?) -> Void)?
    /// The rotation asked of the photo connection (a still that still lands sideways is turned upright).
    var angle: CGFloat = 90
    var front = false
    private var processed: Data?
    private var rawURL: URL?

    init(lookID: String, heif: Bool, processor: FrameProcessor) {
        self.lookID = lookID
        self.heif = heif
        self.processor = processor
    }

    func photoOutput(_ output: AVCapturePhotoOutput, willCapturePhotoFor resolvedSettings: AVCaptureResolvedPhotoSettings) {
        willCapture?()
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil, let data = photo.fileDataRepresentation() else { return }
        if photo.isRawPhoto {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("lahza-\(UUID().uuidString).dng")
            if (try? data.write(to: url)) != nil { rawURL = url }
        } else {
            processed = data
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        let look = self.lookID
        let useHeif = self.heif
        let proc = self.processor
        let data = self.processed
        let raw = self.rawURL
        let done = self.completion
        let angle = self.angle
        let front = self.front
        DispatchQueue.global(qos: .userInitiated).async {
            guard let shot = data else { done?(nil); return }
            let upright = FrameProcessor.uprightStill(data: shot, angle: angle, front: front, context: proc.stillContext) ?? shot
            // R3: the face lens on the photo, rendered on the still itself so it matches the preview
            let original = LensEngine.shared.active ? (LensEngine.shared.renderStill(data: upright) ?? upright) : upright
            let baked = proc.renderStill(data: original, lookID: look, heif: useHeif) ?? original
            let ext = useHeif ? "heic" : "jpg"
            let media = CapturedMedia(kind: .photo, data: baked, fileURL: nil, rawURL: raw, fileExtension: ext,
                                      lookID: look, thumbnail: FrameProcessor.thumbnail(from: baked))
            done?(media)
        }
    }
}
