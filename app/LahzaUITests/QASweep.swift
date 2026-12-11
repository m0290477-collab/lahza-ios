import XCTest

/// Full QA sweep (owner: every tap): taps every control on every screen, with a screenshot per step.
/// It does not stop at the first problem: every missing / off-screen / unhittable control, every tap that
/// plays no sound or haptic, every overlap on the camera body and a crash or freeze are collected and
/// reported together at the end (attachment "qa_issues" + one failing assert listing them).
final class QASweep: XCTestCase {
    var app = XCUIApplication()
    var issues: [String] = []
    var step = 0
    var lang = "en"

    override func setUp() {
        continueAfterFailure = true
    }

    func testQASweepEN() { sweep("en") }
    func testQASweepAR() { sweep("ar") }

    // MARK: helpers

    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    private func feelCount() -> Int {
        let v = (el("qa.feel").value as? String) ?? ""
        return Int(v.split(separator: " ").first ?? "") ?? -1
    }

    private func log(_ s: String) { issues.append("[\(lang)] \(s)") }

    private func shot(_ name: String) {
        step += 1
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = String(format: "qa_%@_%03d_%@", lang, step, name)
        a.lifetime = .keepAlways
        add(a)
    }

    private func alive(_ where_: String) -> Bool {
        if app.state != .runningForeground {
            log("CRASH / not foreground after \(where_) (state \(app.state.rawValue))")
            return false
        }
        return true
    }

    /// Taps a control and checks it: present, on screen, hittable, plays a sound/haptic (when `feel`).
    @discardableResult
    private func press(_ id: String, feel: Bool = true, wait: Double = 5, required: Bool = true, point: Bool = false, shotName: String? = nil) -> Bool {
        let e = el(id)
        guard e.waitForExistence(timeout: wait) else {
            if required { log("missing: \(id)") }
            return false
        }
        let win = app.windows.firstMatch.frame
        let f = e.frame
        if !win.insetBy(dx: -1, dy: -1).contains(CGPoint(x: f.midX, y: f.midY)) { log("off screen: \(id) \(f)") }
        if !point && !e.isHittable { log("not hittable: \(id) \(f)") }
        let before = feelCount()
        if point || !e.isHittable { e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() } else { e.tap() }
        usleep(450_000)
        if feel && before >= 0 {
            let after = feelCount()
            if after >= 0 && after == before { log("no sound/haptic: \(id)") }
        }
        _ = alive("tap \(id)")
        if let n = shotName { shot(n) }
        return true
    }

    private func optional(_ id: String, feel: Bool = true) { press(id, feel: feel, wait: 1.5, required: false) }

    private func checkOverlaps(_ ids: [String], _ name: String) {
        let found = ids.map { ($0, el($0)) }.filter { $0.1.exists && $0.1.frame.width > 1 }
        for i in 0..<found.count {
            for j in (i + 1)..<found.count {
                let a = found[i].1.frame.insetBy(dx: 2, dy: 2), b = found[j].1.frame.insetBy(dx: 2, dy: 2)
                if a.intersects(b) { log("overlap (\(name)): \(found[i].0) × \(found[j].0)") }
            }
        }
        let win = app.windows.firstMatch.frame
        for (id, e) in found where !win.contains(e.frame.insetBy(dx: 1, dy: 1)) { log("leaves the screen (\(name)): \(id) \(e.frame)") }
    }

    private func openDrawer() {
        if !el("drawer.panel").exists { press("drawer.handle") }
        if !el("drawer.panel").waitForExistence(timeout: 4) { log("drawer did not open") }
        usleep(400_000)
    }

    private func closeDrawer() {
        if el("drawer.panel").exists { press("drawer.handle") }
        usleep(500_000)
    }

    private func dismissSystemSheet() {
        // share sheet / document picker: Close or Cancel, else swipe it down
        for name in ["Close", "Cancel"] {
            let b = app.buttons[name]
            if b.waitForExistence(timeout: 1.5) { b.tap(); usleep(600_000); return }
        }
        app.swipeDown(velocity: .fast)
        usleep(800_000)
    }

    private func hubBack() { press("hub.back", feel: false) }

    // MARK: the sweep

    private func sweep(_ l: String) {
        lang = l
        app.launchArguments = ["--ui-testing", "--demo", "--reset", "--onboarded", "-AppleLanguages", "(\(l))", "-AppleLocale", l == "ar" ? "ar_IQ" : "en_US"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        sleep(3)
        shot("camera")
        let theme0 = (el("camera.theme").value as? String) ?? ""

        // camera body
        checkOverlaps(["btn.flash", "toggle.flip", "vf.preview", "btn.roll", "btn.shutter", "dial.look", "label.look", "slot.print",
                       "drawer.handle", "btn.timerMini", "body.counter"], "camera")
        for _ in 0..<3 { press("btn.flash") }
        shot("flash_cycle")
        press("toggle.flip", shotName: "front")
        press("toggle.flip", shotName: "back")
        for id in ["vfchip.uw", "vfchip.w", "vfchip.w2", "vfchip.tele", "vfchip.w"] { optional(id) }
        shot("zoom_chips")
        press("dial.look")
        let dial = el("dial.look")
        for k in 0..<9 {
            if dial.exists { dial.swipeLeft(velocity: 300) }
            usleep(600_000)
            if k % 3 == 0 { shot("look_\(k)") }
        }
        for _ in 0..<3 { press("btn.timerMini") }
        shot("timer_mini")
        _ = el("body.counter").waitForExistence(timeout: 2) ? () : log("missing: body.counter")
        let count0 = (el("body.counter").value as? String) ?? ""
        press("btn.shutter")
        if !el("print.out").waitForExistence(timeout: 6) { log("no print after shutter") }
        sleep(2)
        shot("print")
        sleep(5)
        let count1 = (el("body.counter").value as? String) ?? ""
        if count0 == count1 { log("prints-today counter did not advance (\(count0) → \(count1))") }

        // PRO drawer
        openDrawer()
        shot("drawer")
        press("toggle.auto")
        for k in ["knob.shutter", "knob.iso", "knob.wb", "knob.focus", "knob.ev"] {
            press(k)
            let e = el(k)
            if e.exists { e.swipeUp(velocity: 200); usleep(300_000); e.swipeDown(velocity: 200); usleep(300_000) }
        }
        shot("knobs")
        press("toggle.auto")
        for a in ["aid.grid", "aid.histogram", "aid.zebra", "aid.peaking"] { press(a); press(a) }
        optional("toggle.raw"); optional("toggle.raw")
        for id in ["lens.uw", "lens.w2", "lens.tele", "lens.w"] { optional(id) }
        optional("btn.macro"); optional("btn.macro")
        for _ in 0..<3 { press("btn.timer") }
        shot("drawer_toggles")
        press("switch.capture", shotName: "video_mode")
        closeDrawer()
        press("btn.shutter")
        sleep(2)
        shot("recording")
        press("btn.shutter")
        sleep(2)
        openDrawer()
        press("switch.capture")
        closeDrawer()
        _ = alive("drawer")

        // album
        press("btn.roll", shotName: "album")
        press("roll.filter"); press("roll.filter")
        press("roll.item.0", shotName: "print_detail")
        press("roll.fav"); press("roll.fav")
        press("export.photo"); press("export.frame")
        shot("frame_choice")
        if press("roll.share", required: true) { sleep(2); shot("share_sheet"); dismissSystemSheet() }
        _ = alive("share")

        // decorate
        press("roll.decorate")
        if !el("deco.view").waitForExistence(timeout: 5) { log("decorate did not open") }
        sleep(1)
        for t in ["templates", "frames", "filters", "adjust"] { press("edit.tab.\(t)"); usleep(500_000); shot("edit_\(t)") }
        press("edit.auto"); sleep(2); shot("edit_auto")
        press("edit.undo"); press("edit.redo")
        press("edit.tab.stickers")
        for tab in ["funny", "hearts", "emoji", "words"] {
            press("deco.tab.\(tab)")
            let first = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'deco.item.'")).firstMatch
            if first.waitForExistence(timeout: 2) { first.tap(); usleep(400_000) } else { log("sticker tab \(tab) has no items") }
            shot("deco_\(tab)")
        }
        // drag one far into each corner: it must stay whole inside the print
        let canvas = el("deco.canvas")
        let s0 = el("deco.sticker.0")
        if s0.exists && canvas.exists {
            for corner in [CGVector(dx: -6, dy: -6), CGVector(dx: 6, dy: -6), CGVector(dx: -6, dy: 6), CGVector(dx: 6, dy: 6)] {
                s0.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.15, thenDragTo: s0.coordinate(withNormalizedOffset: corner))
                usleep(500_000)
                let c = canvas.frame.insetBy(dx: -3, dy: -3)
                if !c.contains(el("deco.sticker.0").frame) { log("sticker leaves the print after a corner drag: \(el("deco.sticker.0").frame) vs \(canvas.frame)") }
            }
            shot("deco_corner")
            s0.pinch(withScale: 1.6, velocity: 1.5)
            s0.rotate(0.6, withVelocity: 1.0)
            shot("deco_pinch_rotate")
        } else { log("no sticker placed to drag") }
        press("deco.delete")
        press("export.photo"); press("export.frame")
        press("deco.save")
        if !el("deco.saved").waitForExistence(timeout: 5) { log("decorate save did not confirm") }
        sleep(2)
        shot("deco_saved")
        if el("roll.detail.close").waitForExistence(timeout: 4) {
            press("roll.delete")
            press("roll.delete.confirm", feel: true, wait: 4)
            sleep(1)
            shot("after_delete")
            if el("roll.detail.close").exists { press("roll.detail.close") }
        }
        press("roll.close", shotName: "camera_back")
        _ = alive("album")

        // settings hub
        openDrawer()
        press("btn.settings", shotName: "hub")
        press("hub.capture", shotName: "capture")
        for t in ["toggle.frame", "toggle.hdr", "toggle.mirror"] { press(t); press(t) }
        let f = el("picker.format")
        if f.waitForExistence(timeout: 2) { f.buttons.element(boundBy: 1).tap(); usleep(300_000); f.buttons.element(boundBy: 0).tap() }
        hubBack()
        press("hub.controls", shotName: "controls")
        for t in ["toggle.sounds", "toggle.haptics"] { press(t, feel: false); press(t) }
        press("ctl.test")
        hubBack()
        press("hub.styles", required: false, shotName: "styles")
        press("look.eye.baghdad_dusk", required: false); press("look.eye.baghdad_dusk", required: false)
        press("style.desert_gold", required: false)
        press("style.use", required: false)
        sleep(1)
        if el("styles.import").waitForExistence(timeout: 2) {
            press("styles.import", feel: false)
            sleep(2)
            shot("lut_import_picker")
            dismissSystemSheet()
        }
        if el("hub.back").exists { hubBack() }
        press("hub.guide", shotName: "guide")
        hubBack()
        app.swipeUp()
        press("hub.stats", required: false, shotName: "stats")
        if el("hub.back").exists { hubBack() }
        press("hub.achievements", required: false, shotName: "achievements")
        if el("hub.back").exists { hubBack() }
        // close the hub, then Customize from the drawer
        app.swipeDown(velocity: .fast)
        sleep(1)
        if el("hub.back").exists || el("hub.capture").exists { app.swipeDown(velocity: .fast); sleep(1) }
        openDrawer()
        press("btn.customize", wait: 3)
        if el("customize.view").waitForExistence(timeout: 5) {
            shot("customize")
            for p in ["body", "trim", "bezel", "lens", "buttons", "dial", "flash", "shutter"] { optional("customize.tab.\(p)") }
            optional("customize.swatch.2")
            optional("customize.shape.pebble"); optional("customize.shape.classic")
            optional("customize.preset.mint")
            shot("customize_changed")
            press("customize.cancel")
            sleep(1)
            let theme1 = (el("camera.theme").value as? String) ?? theme0
            if theme1 != theme0 && !theme1.isEmpty { log("Customize Cancel changed the colourway: \(theme0) → \(theme1)") }
        } else { log("Customize did not open") }
        _ = alive("customize")

        // replay intro from Settings
        openDrawer()
        press("btn.settings")
        let replay = el("settings.replay")
        if replay.waitForExistence(timeout: 5) {
            for _ in 0..<4 where !replay.isHittable {
                let win = app.windows.firstMatch
                let c = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                c.press(forDuration: 0.1, thenDragTo: c.withOffset(CGVector(dx: 0, dy: -260)))
                usleep(700_000)
            }
            press("settings.replay")
            if el("intro.view").waitForExistence(timeout: 6) {
                sleep(3); shot("intro_build")
                let confirm = el("intro.confirm")
                if confirm.waitForExistence(timeout: 40) {
                    shot("intro_choose")
                    optional("intro.card.mint")
                    sleep(1)
                    press("intro.confirm")
                    sleep(2); shot("intro_ready")
                    if !el("btn.shutter").waitForExistence(timeout: 20) { log("camera did not come back after the intro") }
                    let theme2 = (el("camera.theme").value as? String) ?? ""
                    if theme2 != "mint" { log("intro pick mint not applied (camera.theme = \(theme2))") }
                } else { log("intro never reached Choose your camera") }
            } else { log("Replay intro did not open the intro") }
        } else { log("missing: settings.replay") }
        shot("end")
        _ = alive("end")

        let rep = XCTAttachment(string: issues.isEmpty ? "no issues" : issues.joined(separator: "\n"))
        rep.name = "qa_issues_\(l)"
        rep.lifetime = .keepAlways
        add(rep)
        XCTAssertTrue(issues.isEmpty, "QA issues (\(issues.count)):\n" + issues.joined(separator: "\n"))
    }
}
