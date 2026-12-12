import AVFoundation
import UIKit

extension CameraEngine {
    // MARK: manual exposure, white balance, focus

    func setManualMode(_ on: Bool) {
        guard on != manual else { return }
        manual = on
        if on {
            let r = readout
            manualValues[.shutter] = manualValues[.shutter] ?? r.shutter
            manualValues[.iso] = manualValues[.iso] ?? Double(r.iso)
            manualValues[.wb] = manualValues[.wb] ?? Double(r.kelvin)
            manualValues[.focus] = manualValues[.focus] ?? Double(r.lensPosition)
        }
        updateDemoExposure()
        guard !isDemo else { return }
        sessionQueue.async {
            if on { self.reapplyManual() } else { self.backToAuto() }
        }
    }

    func setManual(_ param: ManualParam, value: Double) {
        manualValues[param] = value
        var r = readout
        switch param {
        case .shutter: r.shutter = value
        case .iso: r.iso = Float(value)
        case .wb: r.kelvin = Float(value)
        case .focus: r.lensPosition = Float(value)
        case .ev: r.bias = Float(value)
        }
        readout = r
        updateDemoExposure()
        guard !isDemo else { return }
        sessionQueue.async { self.apply(param) }
    }

    func manualValue(_ param: ManualParam) -> Double {
        if let v = manualValues[param] { return v }
        switch param {
        case .shutter: return readout.shutter
        case .iso: return Double(readout.iso)
        case .wb: return Double(readout.kelvin)
        case .focus: return Double(readout.lensPosition)
        case .ev: return Double(readout.bias)
        }
    }

    private func updateDemoExposure() {
        guard isDemo else { return }
        var ev = Float(manualValues[.ev] ?? 0)
        if manual {
            let s = manualValues[.shutter] ?? (1.0 / 120.0)
            let iso = manualValues[.iso] ?? 100
            ev += Float(log2((s * 120.0) * (iso / 100.0)))
        }
        let value = max(-4, min(4, ev))
        dataQueue.async { self.processor.demoExposure = value }
    }

    func reapplyManual() {
        for p in ManualParam.allCases { apply(p) }
    }

    func apply(_ param: ManualParam) {
        guard let dev = device, (try? dev.lockForConfiguration()) != nil else { return }
        defer { dev.unlockForConfiguration() }
        switch param {
        case .shutter, .iso:
            guard manual, dev.isExposureModeSupported(.custom) else { return }
            let f = dev.activeFormat
            let minS = CMTimeGetSeconds(f.minExposureDuration)
            let maxS = CMTimeGetSeconds(f.maxExposureDuration)
            guard minS.isFinite, maxS.isFinite, maxS >= minS, f.maxISO >= f.minISO else { return }
            var want = manualValues[.shutter] ?? CMTimeGetSeconds(dev.exposureDuration)
            if !want.isFinite { want = minS }
            // Clamp in CMTime, not seconds: rounding seconds to a timescale can land just outside the
            // format's range, and setExposureModeCustom throws NSRangeException for that.
            var d = CMTime(seconds: max(minS, min(maxS, want)), preferredTimescale: 1_000_000_000)
            if CMTimeCompare(d, f.minExposureDuration) < 0 { d = f.minExposureDuration }
            if CMTimeCompare(d, f.maxExposureDuration) > 0 { d = f.maxExposureDuration }
            var isoWant = Float(manualValues[.iso] ?? Double(dev.iso))
            if !isoWant.isFinite { isoWant = f.minISO }
            let iso = max(f.minISO, min(f.maxISO, isoWant))
            dev.setExposureModeCustom(duration: d, iso: iso, completionHandler: nil)
        case .wb:
            guard manual, dev.isWhiteBalanceModeSupported(.locked) else { return }
            let k = Float(max(2000, min(10000, manualValues[.wb] ?? 5200)))
            let tt = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: k, tint: 0)
            let g = Self.validGains(dev.deviceWhiteBalanceGains(for: tt), device: dev)
            dev.setWhiteBalanceModeLocked(with: g, completionHandler: nil)
        case .focus:
            guard manual, dev.isLockingFocusWithCustomLensPositionSupported else { return }
            var lpWant = manualValues[.focus] ?? 0.6
            if !lpWant.isFinite { lpWant = 0.6 }
            let lp = Float(max(0, min(1, lpWant)))
            dev.setFocusModeLocked(lensPosition: lp, completionHandler: nil)
        case .ev:
            var v = Float(manualValues[.ev] ?? 0)
            if !v.isFinite { v = 0 }
            guard dev.maxExposureTargetBias >= dev.minExposureTargetBias else { return }
            dev.setExposureTargetBias(max(dev.minExposureTargetBias, min(dev.maxExposureTargetBias, v)), completionHandler: nil)
        }
    }

    /// White-balance gains AVFoundation will accept: each channel finite and within 1...maxWhiteBalanceGain.
    static func validGains(_ gains: AVCaptureDevice.WhiteBalanceGains, device: AVCaptureDevice) -> AVCaptureDevice.WhiteBalanceGains {
        let m = max(1, device.maxWhiteBalanceGain.isFinite ? device.maxWhiteBalanceGain : 1)
        func c(_ v: Float) -> Float { v.isFinite ? max(1, min(m, v)) : 1 }
        return AVCaptureDevice.WhiteBalanceGains(redGain: c(gains.redGain), greenGain: c(gains.greenGain), blueGain: c(gains.blueGain))
    }

    private func backToAuto() {
        guard let dev = device, (try? dev.lockForConfiguration()) != nil else { return }
        if dev.isExposureModeSupported(.continuousAutoExposure) { dev.exposureMode = .continuousAutoExposure }
        if dev.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { dev.whiteBalanceMode = .continuousAutoWhiteBalance }
        if dev.isFocusModeSupported(.continuousAutoFocus) { dev.focusMode = .continuousAutoFocus }
        dev.unlockForConfiguration()
    }

    func startReadoutTimer() {
        readoutTimer?.invalidate()
        // 4 Hz: each change re-renders every view that watches the engine
        // build 55 (idle power): 4 Hz while the PRO drawer shows the readouts, 1 Hz otherwise
        let iv: TimeInterval = readoutFast ? 0.25 : 1.0
        readoutTimer = Timer.scheduledTimer(withTimeInterval: iv, repeats: true) { [weak self] _ in
            self?.pollReadout()
        }
        // let iOS batch this wake-up with others (fewer CPU wake-ups, less heat)
        readoutTimer?.tolerance = iv * 0.25
    }

    /// Reads the live device values on the session queue (where the device is swapped on lens changes),
    /// then publishes them on main. Skips a tick while the previous read is still queued.
    private func pollReadout() {
        guard !readoutPending else { return }
        readoutPending = true
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let live = self.device.map { Self.liveReadout($0) }
            DispatchQueue.main.async {
                self.readoutPending = false
                guard let live else { return }
                var r = self.readout
                if let v = live.shutter { r.shutter = v }
                if let v = live.iso { r.iso = v }
                if let v = live.kelvin { r.kelvin = v }
                if let v = live.lensPosition { r.lensPosition = v }
                if let v = live.bias { r.bias = v }
                if r != self.readout { self.readout = r }
            }
        }
    }

    struct LiveReadout {
        var shutter: Double?
        var iso: Float?
        var kelvin: Float?
        var lensPosition: Float?
        var bias: Float?
    }

    static func liveReadout(_ d: AVCaptureDevice) -> LiveReadout {
        var out = LiveReadout()
        let sh = CMTimeGetSeconds(d.exposureDuration)
        if sh.isFinite, sh > 0 { out.shutter = sh }
        if d.iso.isFinite, d.iso > 0 { out.iso = d.iso }
        // The live gains AVFoundation reports can sit outside 1...maxWhiteBalanceGain (seen on iPhone 17
        // Pro Max, iOS 27.3), and temperatureAndTintValues(for:) raises NSInvalidArgumentException for
        // those. That uncaught exception killed builds 1-2 a few seconds after launch. Clamp first.
        let g = validGains(d.deviceWhiteBalanceGains, device: d)
        let tt = d.temperatureAndTintValues(for: g)
        if tt.temperature.isFinite, tt.temperature > 0 { out.kelvin = max(1000, min(20000, tt.temperature)) }
        if d.lensPosition.isFinite { out.lensPosition = d.lensPosition }
        if d.exposureTargetBias.isFinite { out.bias = d.exposureTargetBias }
        return out
    }

    // MARK: values on the exposure ring

    static let shutterStops: [Double] = [1.0 / 8000, 1.0 / 4000, 1.0 / 2000, 1.0 / 1000, 1.0 / 500, 1.0 / 250,
                                         1.0 / 125, 1.0 / 60, 1.0 / 30, 1.0 / 15, 1.0 / 8, 1.0 / 4, 1.0 / 2, 1]
    static let isoStops: [Double] = [25, 32, 40, 50, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800,
                                     1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400, 8000, 10000, 12800]

    func ringValues(for param: ManualParam) -> [Double] {
        switch param {
        case .shutter:
            guard let f = device?.activeFormat else { return Self.shutterStops }
            let lo = CMTimeGetSeconds(f.minExposureDuration), hi = CMTimeGetSeconds(f.maxExposureDuration)
            let v = Self.shutterStops.filter { $0 >= lo * 0.98 && $0 <= hi * 1.02 }
            return v.isEmpty ? Self.shutterStops : v
        case .iso:
            guard let f = device?.activeFormat else { return Array(Self.isoStops.prefix(24)) }
            let v = Self.isoStops.filter { $0 >= Double(f.minISO) * 0.98 && $0 <= Double(f.maxISO) * 1.02 }
            return v.isEmpty ? Self.isoStops : v
        case .wb:
            return stride(from: 2000.0, through: 10000.0, by: 250.0).map { $0 }
        case .focus:
            return stride(from: 0.0, through: 1.0001, by: 0.05).map { min(1, $0) }
        case .ev:
            return stride(from: -3.0, through: 3.0001, by: 1.0 / 3.0).map { ($0 * 3).rounded() / 3 }
        }
    }

    static func label(_ param: ManualParam, _ v: Double) -> String {
        switch param {
        case .shutter:
            if v >= 0.99 { return "1\"" }
            if v >= 0.3 { return String(format: "1/%.0f", 1 / v) }
            return "1/\(Int((1 / v).rounded()))"
        case .iso: return "\(Int(v.rounded()))"
        case .wb: return "\(Int(v.rounded()))K"
        case .focus:
            if v >= 0.999 { return "∞" }
            return "\(Int((v * 100).rounded()))"
        case .ev:
            if abs(v) < 0.01 { return "0" }
            let s = v > 0 ? "+" : "−"
            return s + String(format: "%.1f", abs(v))
        }
    }

    static func nearestIndex(_ values: [Double], _ v: Double, log: Bool) -> Int {
        guard !values.isEmpty else { return 0 }
        var best = 0
        var bestD = Double.greatestFiniteMagnitude
        for (i, x) in values.enumerated() {
            let d = log ? abs(Foundation.log(max(x, 1e-6)) - Foundation.log(max(v, 1e-6))) : abs(x - v)
            if d < bestD { bestD = d; best = i }
        }
        return best
    }

    // MARK: focus / flash

    /// Tap to focus + meter. Point is normalized in the portrait viewfinder (0...1, top-left origin).
    func focus(at p: CGPoint) {
        guard !isDemo, let dev = device else { return }
        let front = dev.position == .front
        let q = front ? CGPoint(x: 1 - p.x, y: p.y) : p   // the selfie preview is mirrored
        let poi: CGPoint
        switch Int(previewAngle.rounded()) {
        case 0: poi = CGPoint(x: q.x, y: q.y)
        case 180: poi = CGPoint(x: 1 - q.x, y: 1 - q.y)
        case 270: poi = CGPoint(x: 1 - q.y, y: q.x)
        default: poi = CGPoint(x: q.y, y: 1 - q.x)
        }
        let isManual = manual
        sessionQueue.async {
            guard (try? dev.lockForConfiguration()) != nil else { return }
            if !isManual, dev.isFocusPointOfInterestSupported, dev.isFocusModeSupported(.autoFocus) {
                dev.focusPointOfInterest = poi
                dev.focusMode = .autoFocus
            }
            if !isManual, dev.isExposurePointOfInterestSupported {
                dev.exposurePointOfInterest = poi
                dev.exposureMode = .continuousAutoExposure
            }
            dev.isSubjectAreaChangeMonitoringEnabled = true
            dev.unlockForConfiguration()
        }
    }

    /// Long-press / half-press AE/AF lock (B10): focus and meter at the point once, then hold both until unlocked.
    func lockFocusExposure(at p: CGPoint?) {
        guard !isDemo, let dev = device else { return }
        if let p { focus(at: p) }
        let isManual = manual
        sessionQueue.asyncAfter(deadline: .now() + 0.45) {
            guard !isManual, (try? dev.lockForConfiguration()) != nil else { return }
            if dev.isFocusModeSupported(.locked) { dev.focusMode = .locked }
            if dev.isExposureModeSupported(.locked) { dev.exposureMode = .locked }
            dev.isSubjectAreaChangeMonitoringEnabled = false
            dev.unlockForConfiguration()
        }
    }

    /// Back to continuous auto focus + exposure (centre), unless the person is in manual.
    func unlockFocusExposure() {
        guard !isDemo, let dev = device else { return }
        let isManual = manual
        sessionQueue.async {
            guard !isManual, (try? dev.lockForConfiguration()) != nil else { return }
            if dev.isFocusPointOfInterestSupported { dev.focusPointOfInterest = CGPoint(x: 0.5, y: 0.5) }
            if dev.isFocusModeSupported(.continuousAutoFocus) { dev.focusMode = .continuousAutoFocus }
            if dev.isExposurePointOfInterestSupported { dev.exposurePointOfInterest = CGPoint(x: 0.5, y: 0.5) }
            if dev.isExposureModeSupported(.continuousAutoExposure) { dev.exposureMode = .continuousAutoExposure }
            dev.unlockForConfiguration()
        }
    }

    func cycleFlash() {
        guard flashAvailable else { return }
        if mode == .video {
            flash = (flash == .on) ? .off : .on
            let on = flash == .on
            guard !isDemo, let dev = device, dev.hasTorch else { return }
            sessionQueue.async {
                guard (try? dev.lockForConfiguration()) != nil else { return }
                dev.torchMode = on ? .on : .off
                dev.unlockForConfiguration()
            }
            return
        }
        switch flash {
        case .off: flash = .auto
        case .auto: flash = .on
        default: flash = .off
        }
    }

    // MARK: Camera Control (hardware button on supported models)

    func configureControls(device: AVCaptureDevice) {
        guard session.supportsControls else { return }
        // The controls delegate has to be set before any control is added.
        session.setControlsDelegate(self, queue: sessionQueue)
        for c in session.controls { session.removeControl(c) }
        let bias = AVCaptureSystemExposureBiasSlider(device: device)
        if session.canAddControl(bias) { session.addControl(bias) }
        let zoom = AVCaptureSystemZoomSlider(device: device)
        if session.canAddControl(zoom) { session.addControl(zoom) }
        let names = LookLibrary.shared.looks.map { $0.name }
        guard !names.isEmpty else { return }
        let picker = AVCaptureIndexPicker(L("control.look"), symbolName: "camera.filters", localizedIndexTitles: names)
        picker.selectedIndex = max(0, min(names.count - 1, LookLibrary.shared.index(of: lookID)))
        picker.setActionQueue(DispatchQueue.main) { [weak self] i in
            self?.onLookFromControl?(i)
        }
        if session.canAddControl(picker) { session.addControl(picker) }
        // launch build: switch the camera body from the Camera Control (only cameras the person can use)
        let cams = cameraControlTitles
        if cams.count > 1 {
            let body = AVCaptureIndexPicker("Camera", symbolName: "camera.on.rectangle", localizedIndexTitles: cams)
            body.selectedIndex = max(0, min(cams.count - 1, cameraControlIndex))
            body.setActionQueue(DispatchQueue.main) { [weak self] i in self?.onCameraFromControl?(i) }
            if session.canAddControl(body) { session.addControl(body) }
        }
    }
}

extension CameraEngine: AVCaptureSessionControlsDelegate {
    func sessionControlsDidBecomeActive(_ session: AVCaptureSession) {}
    func sessionControlsWillEnterFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsWillExitFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsDidBecomeInactive(_ session: AVCaptureSession) {}
}
