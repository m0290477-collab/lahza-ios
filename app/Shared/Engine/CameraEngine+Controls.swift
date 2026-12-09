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
            let s = max(minS, min(maxS, manualValues[.shutter] ?? CMTimeGetSeconds(dev.exposureDuration)))
            let iso = max(f.minISO, min(f.maxISO, Float(manualValues[.iso] ?? Double(dev.iso))))
            dev.setExposureModeCustom(duration: CMTime(seconds: s, preferredTimescale: 1_000_000), iso: iso, completionHandler: nil)
        case .wb:
            guard manual, dev.isWhiteBalanceModeSupported(.locked) else { return }
            let k = Float(manualValues[.wb] ?? 5200)
            let tt = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: k, tint: 0)
            var g = dev.deviceWhiteBalanceGains(for: tt)
            let m = dev.maxWhiteBalanceGain
            g.redGain = max(1, min(m, g.redGain))
            g.greenGain = max(1, min(m, g.greenGain))
            g.blueGain = max(1, min(m, g.blueGain))
            dev.setWhiteBalanceModeLocked(with: g, completionHandler: nil)
        case .focus:
            guard manual, dev.isLockingFocusWithCustomLensPositionSupported else { return }
            let lp = Float(max(0, min(1, manualValues[.focus] ?? 0.6)))
            dev.setFocusModeLocked(lensPosition: lp, completionHandler: nil)
        case .ev:
            let v = Float(manualValues[.ev] ?? 0)
            dev.setExposureTargetBias(max(dev.minExposureTargetBias, min(dev.maxExposureTargetBias, v)), completionHandler: nil)
        }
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
        readoutTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: true) { [weak self] _ in
            self?.pollReadout()
        }
    }

    private func pollReadout() {
        guard let d = device else { return }
        var r = readout
        r.shutter = CMTimeGetSeconds(d.exposureDuration)
        r.iso = d.iso
        let tt = d.temperatureAndTintValues(for: d.deviceWhiteBalanceGains)
        r.kelvin = tt.temperature
        r.lensPosition = d.lensPosition
        r.bias = d.exposureTargetBias
        if r != readout { readout = r }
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
        let poi = front ? CGPoint(x: p.y, y: p.x) : CGPoint(x: p.y, y: 1 - p.x)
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
        for c in session.controls { session.removeControl(c) }
        let bias = AVCaptureSystemExposureBiasSlider(device: device)
        if session.canAddControl(bias) { session.addControl(bias) }
        let zoom = AVCaptureSystemZoomSlider(device: device)
        if session.canAddControl(zoom) { session.addControl(zoom) }
        let names = LookLibrary.shared.looks.map { $0.name }
        let picker = AVCaptureIndexPicker(L("control.look"), symbolName: "camera.filters", localizedIndexTitles: names)
        picker.selectedIndex = LookLibrary.shared.index(of: lookID)
        picker.setActionQueue(DispatchQueue.main) { [weak self] i in
            self?.onLookFromControl?(i)
        }
        if session.canAddControl(picker) { session.addControl(picker) }
        session.setControlsDelegate(self, queue: sessionQueue)
    }
}

extension CameraEngine: AVCaptureSessionControlsDelegate {
    func sessionControlsDidBecomeActive(_ session: AVCaptureSession) {}
    func sessionControlsWillEnterFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsWillExitFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsDidBecomeInactive(_ session: AVCaptureSession) {}
}
