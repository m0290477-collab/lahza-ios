import XCTest

/// Taps every control of the instant camera in demo mode (simulator, bundled scene instead of a camera)
/// and records screenshots.
final class LahzaUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    private func launch(_ extra: [String] = [], lang: String = "en", onboarded: Bool = true) {
        app.launchArguments = ["--ui-testing", "--demo", "--reset", onboarded ? "--onboarded" : "--no-onboard",
                               "-AppleLanguages", "(\(lang))", "-AppleLocale", lang == "ar" ? "ar_IQ" : "en_US"] + extra
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        sleep(2)
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func el(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tap(_ id: String, _ file: StaticString = #filePath, _ line: UInt = #line) {
        let e = el(id)
        XCTAssertTrue(e.waitForExistence(timeout: 6), "missing \(id)", file: file, line: line)
        if e.exists { e.tap() }
        usleep(350_000)
    }

    /// Tap at the element's centre even if XCUITest thinks something covers it (film strip in a clipped drawer).
    private func tapPoint(_ id: String, _ file: StaticString = #filePath, _ line: UInt = #line) {
        let e = el(id)
        XCTAssertTrue(e.waitForExistence(timeout: 6), "missing \(id)", file: file, line: line)
        if e.exists { e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        usleep(350_000)
    }

    /// Swipe a horizontal strip until the element is hittable (right first: back towards the start, then left).
    private func reveal(_ id: String, in strip: String) {
        let e = el(id), s = el(strip)
        guard s.waitForExistence(timeout: 6) else { return }
        for _ in 0..<8 where !(e.exists && e.isHittable) { s.swipeRight(velocity: 400); usleep(450_000) }
        for _ in 0..<12 where !(e.exists && e.isHittable) { s.swipeLeft(velocity: 400); usleep(450_000) }
    }

    private func tapIfPresent(_ id: String) {
        let e = el(id)
        if e.waitForExistence(timeout: 2) { e.tap(); usleep(300_000) }
    }

    private func value(_ id: String) -> String {
        (el(id).value as? String) ?? ""
    }

    private func openDrawer() {
        if !el("drawer.panel").exists { tap("drawer.handle") }
        XCTAssertTrue(el("drawer.panel").waitForExistence(timeout: 4), "drawer did not open")
        usleep(400_000)
    }

    private func closeDrawer() {
        if el("drawer.panel").exists { tap("drawer.handle") }
        usleep(500_000)
    }

    func testCameraControls() {
        launch()
        shot("01_camera")
        // body
        tap("btn.flash")
        tap("btn.flash")
        tap("btn.flash")
        tapIfPresent("toggle.flip")
        tapIfPresent("toggle.flip")
        el("dial.look").tap()
        XCTAssertTrue(el("vf.lookToast").waitForExistence(timeout: 1.5), "the look name should pop up on the glass")
        usleep(300_000)
        tap("dial.look")
        el("dial.look").swipeRight()
        usleep(500_000)
        tapIfPresent("vfchip.uw")
        tapIfPresent("vfchip.w")
        // drag on the glass: exposure (up/down) and focus (left/right)
        el("vf.preview").swipeUp()
        el("vf.preview").swipeLeft()
        usleep(400_000)
        // shutter: flash, clack, the print comes out
        let before = Int(value("btn.roll")) ?? 0
        tap("btn.shutter")
        XCTAssertTrue(el("print.out").waitForExistence(timeout: 6), "print should slide out after a shot")
        sleep(1)
        shot("02_print")
        XCTAssertEqual(Int(value("btn.roll")), before + 1, "print counter should advance after a shot")
        sleep(6)
        // pro drawer: every pro control
        openDrawer()
        shot("03_drawer")
        for k in ["knob.shutter", "knob.iso", "knob.wb", "knob.focus", "knob.ev"] { tap(k) }
        el("knob.iso").swipeUp()
        el("knob.ev").swipeDown()
        XCTAssertEqual(value("toggle.auto"), "Manual", "turning a manual knob switches to manual")
        shot("04_manual")
        tap("toggle.auto")
        tapPoint("look.tigris_night")
        tapPoint("look.silver60")
        for a in ["aid.grid", "aid.histogram", "aid.zebra", "aid.peaking"] { tap(a) }
        tapIfPresent("toggle.raw")
        tapIfPresent("toggle.raw")
        shot("05_aids")
        for a in ["aid.histogram", "aid.zebra", "aid.peaking", "aid.grid"] { tap(a) }
        tapIfPresent("lens.uw")
        tapIfPresent("lens.w2")
        tapIfPresent("lens.w")
        tapIfPresent("btn.macro")
        tapIfPresent("btn.macro")
        tap("btn.timer")
        tap("btn.timer")
        tap("btn.timer")
        XCTAssertEqual(value("btn.timer"), "Off")
        // video (build 55: the switch is on the body)
        closeDrawer()
        tap("switch.capture")
        tap("btn.shutter")
        sleep(3)
        XCTAssertEqual(value("led.rec"), "On")
        shot("06_recording")
        tap("btn.shutter")
        sleep(3)
        tap("switch.capture")
        let vf = el("vf.preview")
        if vf.waitForExistence(timeout: 3) { vf.tap() }
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Build 14: every mood camera body draws its decorations and keeps every control on screen, apart.
    func testMoodBodies() {
        let moods = ["funny", "love", "rage", "luxury", "royal", "horror", "party", "nostalgia", "chill", "mystery", "sad", "energy"]
        for m in moods {
            launch(["-theme", m])
            XCTAssertEqual(value("camera.theme"), m, "camera opens as \(m)")
            XCTAssertTrue(el("camera.mood").waitForExistence(timeout: 4), "\(m) decorations")
            checkLayout(cameraIDs, name: "layout_mood_\(m)")
            shot("30_mood_\(m)")
            app.terminate()
        }
    }

    /// Build 15 (owner): the app is all English; no visible text may contain Arabic letters (even on an
    /// Arabic-language device).
    func testNoArabic() {
        launch([], lang: "ar")
        func check(_ screen: String) {
            let texts = app.descendants(matching: .any).allElementsBoundByIndex.prefix(400).map { $0.label + " " + (($0.value as? String) ?? "") }
            for t in texts where t.unicodeScalars.contains(where: { (0x0600...0x06FF).contains(Int($0.value)) }) {
                XCTFail("Arabic text on \(screen): \(t)")
            }
        }
        check("camera")
        openDrawer()
        check("drawer")
        tap("btn.settings")
        sleep(1)
        check("settings")
        tap("settings.close")
        sleep(1)
        openDrawer()
        tap("btn.customize")
        sleep(2)
        check("customize")
    }

    /// Build 15: the viewfinder has the same frame in Photo and Video mode.
    func testViewfinderSameInVideo() {
        launch()
        let vf = el("vf.preview")
        XCTAssertTrue(vf.waitForExistence(timeout: 6))
        let photo = vf.frame
        tap("switch.capture")
        sleep(1)
        let video = el("vf.preview").frame
        XCTAssertEqual(photo.minX, video.minX, accuracy: 1, "same x")
        XCTAssertEqual(photo.minY, video.minY, accuracy: 1, "same y")
        XCTAssertEqual(photo.width, video.width, accuracy: 1, "same width")
        XCTAssertEqual(photo.height, video.height, accuracy: 1, "same height")
        shot("34_video_viewfinder")
    }

    /// Build 15: swiping the viewfinder switches camera bodies one step at a time, quickly, and the camera shown
    /// always matches the expected one (12 swipes forward, 2 back).
    func testSwipeCameras() {
        // build 27 (owner): the viewfinder camera switcher (pill + swipe) is gone. Swiping the viewfinder must
        // leave the selected camera alone, keep the shutter and never take the app down.
        launch(["-theme", "funny"])
        let vf = el("vf.preview")
        XCTAssertTrue(vf.waitForExistence(timeout: 6))
        XCTAssertEqual(value("camera.theme"), "funny")
        for _ in 1...4 {
            vf.swipeLeft(velocity: .fast)
            usleep(450_000)
            XCTAssertEqual(value("camera.theme"), "funny", "swipe left keeps the camera")
        }
        for _ in 1...2 {
            el("vf.preview").swipeRight(velocity: .fast)
            usleep(450_000)
            XCTAssertEqual(value("camera.theme"), "funny", "swipe right keeps the camera")
        }
        shot("33_swipe_no_switch")
        XCTAssertTrue(el("btn.shutter").exists)
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Build 14: Styles lists the mood cameras; one tap picks it (selected) and the camera follows.
    func testStylesMoodPick() {
        launch()
        openDrawer()
        tap("btn.customize")
        XCTAssertTrue(el("customize.view").waitForExistence(timeout: 5))
        sleep(1)
        reveal("customize.preset.love", in: "customize.presets")
        tapPoint("customize.preset.love")
        sleep(1)
        shot("31_customize_moods")
        // the pick sweeps the camera; Done comes back once the sweep settles
        XCTAssertTrue(el("customize.done").waitForExistence(timeout: 20), "done")
        tapPoint("customize.done")
        sleep(1)
        XCTAssertEqual(value("camera.theme"), "love", "camera follows the pick")
        shot("32_camera_love")
    }

    /// Every control on the camera body sits inside the screen and no two overlap (any iPhone size).
    func testLayoutNoOverlap() {
        launch()
        checkLayout(cameraIDs, name: "layout_camera")
        shot("00_layout")
        openDrawer()
        var drawer = ["drawer.handle", "toggle.auto", "btn.customize", "btn.settings", "knob.shutter", "knob.iso", "knob.wb", "knob.focus", "knob.ev",
                      "aid.grid", "aid.histogram", "aid.zebra", "aid.peaking", "btn.timer"]
        for opt in ["toggle.raw", "lens.uw", "lens.w", "lens.w2", "lens.tele", "btn.macro"] where el(opt).exists { drawer.append(opt) }
        checkLayout(drawer, name: "layout_drawer")
        shot("00_layout_drawer")
    }

    private let cameraIDs = ["btn.flash", "toggle.flip", "switch.capture", "vf.preview", "btn.roll", "btn.shutter",
                             "dial.look", "label.look", "slot.print", "drawer.handle"]

    /// The camera body sits in the middle of the screen (both ways) and never leaves it.
    func testCentred() {
        launch()
        let screen = app.windows.firstMatch.frame
        let body = el("camera.body")
        XCTAssertTrue(body.waitForExistence(timeout: 6), "missing camera.body")
        let b = body.frame
        let a = XCTAttachment(string: "screen \(screen)\nbody \(b)\nleft \(b.minX - screen.minX) right \(screen.maxX - b.maxX) top \(b.minY - screen.minY) bottom \(screen.maxY - b.maxY)")
        a.name = "centring"
        a.lifetime = .keepAlways
        add(a)
        XCTAssertEqual(b.midX, screen.midX, accuracy: 2, "body centred left/right")
        XCTAssertTrue(screen.contains(b), "body on screen")
        // the flash block stands on top, so the body sits a little lower; the band below must stay small
        XCTAssertLessThan(screen.maxY - b.maxY, 60, "no big empty band under the camera")
        XCTAssertFalse(el("vf.grid").exists, "grid off by default")
        XCTAssertFalse(el("vf.histogram").exists, "histogram off by default")
        XCTAssertFalse(el("vf.selfie").exists, "no FRONT label")
        shot("00_centred")
    }

    /// Build 10: every colourway card in "Choose your camera" is picked on the first tap (shown selected),
    /// and the last one picked is the camera's colourway after Ready.
    func testIntroPickEach() {
        launch(onboarded: false)
        let confirm = el("intro.confirm")
        XCTAssertTrue(confirm.waitForExistence(timeout: 60), "choose your camera step")
        sleep(1)
        let cards = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'intro.card.'"))
        let ids = cards.allElementsBoundByIndex.map { $0.identifier }
        XCTAssertGreaterThanOrEqual(ids.count, 3, "colourway cards")
        var last = ""
        for id in ids {
            let c = el(id)
            if !c.isHittable { // bring it into view the way a person would: swipe the carousel
                for _ in 0..<6 where !c.isHittable { cards.firstMatch.swipeLeft(velocity: 200); usleep(500_000) }
            }
            c.tap()
            usleep(900_000)
            XCTAssertEqual(c.value as? String, "selected", "\(id) selected on the first tap")
            last = String(id.dropFirst("intro.card.".count))
        }
        shot("16_intro_pick_each")
        confirm.tap()
        XCTAssertTrue(el("btn.shutter").waitForExistence(timeout: 30), "camera after the intro")
        sleep(1)
        XCTAssertEqual(value("camera.theme"), last, "the last pick is the camera's colourway")
        // the intro is gone and takes no taps: the shutter works
        tap("btn.shutter")
        XCTAssertTrue(el("print.out").waitForExistence(timeout: 6), "shutter works right after the intro")
    }

    /// Build 9: the print that comes out of the slot lifts fully into view (it was cut off by the screen bottom).
    func testPrintVisible() {
        launch(["--hold-print"])
        let screen = app.windows.firstMatch.frame
        tap("btn.shutter")
        XCTAssertTrue(el("print.out").waitForExistence(timeout: 6), "print should come out")
        sleep(3)
        let f = el("print.out").frame
        let a = XCTAttachment(string: "screen \(screen)\nprint \(f)")
        a.name = "print_frame"
        a.lifetime = .keepAlways
        add(a)
        shot("print_visible")
        XCTAssertTrue(screen.insetBy(dx: -2, dy: -2).contains(f), "the whole print is on screen: \(f) in \(screen)")
        XCTAssertGreaterThan(f.height, 150, "the print is shown big enough")
    }

    /// Portrait lock (like the system Camera): turning the phone keeps the screen and the camera body as
    /// they are; only the icons turn. The shutter still works sideways.
    func testLandscape() {
        launch()
        let before = el("camera.body").frame
        let shutterBefore = el("btn.shutter").frame
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        shot("16_landscape")
        let win = app.windows.firstMatch.frame
        XCTAssertLessThan(win.width, win.height, "interface stays portrait")
        XCTAssertEqual(el("camera.body").frame, before, "the body does not move or squeeze")
        XCTAssertEqual(el("btn.shutter").frame, shutterBefore, "controls stay put")
        checkLayout(cameraIDs, name: "layout_landscape")
        tap("btn.shutter")
        XCTAssertTrue(el("print.out").waitForExistence(timeout: 6), "print in landscape")
        sleep(2)
        shot("17_landscape_print")
        XCUIDevice.shared.orientation = .landscapeRight
        sleep(2)
        shot("18_landscape_right")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Decorate a print: sticker shop, add, move, pinch, twist, remove, save as a new print.
    /// Build 28 editor: Auto adds an edit, a second Auto gives another variation, undo / redo walk the
    /// history, Revert (confirmed) goes back to the photo as taken.
    func testEditorUndoRevert() {
        launch(["-scene", "decorate"])
        XCTAssertTrue(el("edit.auto").waitForExistence(timeout: 45), "editor opens")
        sleep(2)
        XCTAssertFalse(el("edit.undo").isEnabled, "nothing to undo yet")
        XCTAssertFalse(el("edit.revert").isEnabled, "nothing to revert yet")
        shot("e1_open")
        tap("edit.auto"); sleep(4)
        XCTAssertTrue(el("edit.undo").isEnabled, "auto is undoable")
        XCTAssertTrue(el("edit.revert").isEnabled, "auto can be reverted")
        shot("e2_auto1")
        tap("edit.auto"); sleep(4)
        shot("e3_auto2")
        tap("edit.undo"); sleep(1)
        XCTAssertTrue(el("edit.redo").isEnabled, "redo after undo")
        XCTAssertTrue(el("edit.undo").isEnabled, "one more step to undo")
        tap("edit.undo"); sleep(1)
        XCTAssertFalse(el("edit.undo").isEnabled, "back at the start")
        XCTAssertFalse(el("edit.revert").isEnabled, "undo all = original")
        shot("e4_undone")
        tap("edit.redo"); sleep(1)
        XCTAssertTrue(el("edit.revert").isEnabled, "redo brings the edit back")
        tap("edit.revert")
        tap("edit.revert.confirm"); sleep(1)
        XCTAssertFalse(el("edit.revert").isEnabled, "reverted to original")
        XCTAssertTrue(el("edit.undo").isEnabled, "revert itself is undoable")
        shot("e5_reverted")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Build 41: a recorded clip opens in the same editor as a photo, plays in the print window, takes a template,
    /// a filter, a sticker and Auto (undoable), and Save exports the video back into the album.
    func testVideoEditor() {
        launch(["-scene", "decorate-video", "--demo-export", "--small-export"])
        XCTAssertTrue(el("edit.auto").waitForExistence(timeout: 45), "video editor opens")
        let canvas = el("video.canvas")
        XCTAssertTrue(canvas.waitForExistence(timeout: 10), "the clip is in the print window")
        for _ in 0..<20 where value("video.canvas") != "playing" { usleep(500_000) }
        XCTAssertEqual(value("video.canvas"), "playing", "the clip plays")
        XCTAssertEqual(el("export.photo").label, "Video only", "Video only choice")
        shot("v1_open")
        tap("edit.tab.templates")
        let tpl = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'edit.template.'")).element(boundBy: 1)
        if tpl.waitForExistence(timeout: 4) { tpl.tap(); usleep(500_000) }
        tap("edit.tab.filters")
        tap("edit.filter.mono")
        sleep(1)
        shot("v2_template_mono")
        tap("edit.tab.stickers")
        tap("deco.tab.funny")
        tap("deco.item.a.crown")
        XCTAssertTrue(el("edit.undo").isEnabled, "edits are undoable")
        tap("edit.auto"); sleep(3)
        shot("v3_auto")
        tap("edit.undo"); sleep(1)
        XCTAssertTrue(el("edit.redo").isEnabled, "redo after undo")
        tap("edit.redo"); sleep(1)
        tap("edit.tab.templates")
        tap("deco.save")
        XCTAssertTrue(el("video.saving").waitForExistence(timeout: 30), "export progress shows")
        let done = el("deco.saved").waitForExistence(timeout: 240) || !el("edit.auto").exists
        XCTAssertTrue(done, "video saved")
        sleep(3)
        XCTAssertFalse(el("edit.auto").exists, "editor closed after save")
        shot("v4_album_after_save")
        // the album still holds exactly one print for the clip
        let close = el("roll.detail.close")
        if close.waitForExistence(timeout: 4) { close.tap() }
        XCTAssertTrue(el("roll.item.0").waitForExistence(timeout: 4), "the edited clip is in the album")
        XCTAssertFalse(el("roll.item.1").exists, "no second copy")
        shot("v5_album")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Build 54 (owner crash on build 53): Save on a full-size clip (1080p, 60 fps, 10 s, stored on its side) with
    /// exactly the owner's edit: Mono, Slow-mo, Snow, Developing, Video only. The export runs at full size (no
    /// --small-export), finishes, the editor closes and the app is still running.
    func testVideoSaveSlowSnowFullSize() {
        launch(["-scene", "decorate-video", "--demo-export", "--demo-long"])
        XCTAssertTrue(el("edit.auto").waitForExistence(timeout: 240), "video editor opens on the long clip")
        XCTAssertEqual(el("export.photo").label, "Video only", "Video only choice")
        tap("edit.tab.filters")
        tap("edit.filter.mono")
        tap("edit.tab.effects")
        tap("fx.speed.slow")
        tap("fx.motion.snow")
        tap("fx.develop")
        sleep(1)
        XCTAssertTrue(el("fx.speed.slow").isSelected, "slow-mo on")
        shot("s1_owner_recipe")
        tap("deco.save")
        XCTAssertTrue(el("video.saving").waitForExistence(timeout: 30), "export progress shows")
        let done = el("deco.saved").waitForExistence(timeout: 1500) || !el("edit.auto").exists
        XCTAssertFalse(el("video.export.error").exists, "no export error")
        XCTAssertTrue(done, "full-size slow-mo video saved")
        XCTAssertEqual(app.state, .runningForeground, "still running after the save")
        sleep(3)
        shot("s2_saved")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Build 58 (owner crash on build 57: Funny template, With frame, Save died at 14 %): a full-size 4K clip
    /// (what build 57 records) saved With frame through a template, stickers and effects; the app must still run.
    func testVideoSaveFramed4K() { framedSave(["--demo-4k"], name: "4K") }
    /// Build 60: the same framed save on the full-size 1080p 60 fps 10 s clip (what Lahza records by default again).
    func testVideoSaveFramedFullSize() { framedSave(["--demo-full-short"], name: "1080p") }

    private func framedSave(_ clip: [String], name: String) {
        launch(["-scene", "decorate-video", "--demo-export"] + clip)
        XCTAssertTrue(el("edit.auto").waitForExistence(timeout: 900), "video editor opens on the \(name) clip")
        tap("edit.tab.templates")
        let funny = el("edit.template.funny")
        if funny.waitForExistence(timeout: 4) { funny.tap() } else {
            let tpl = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'edit.template.'")).element(boundBy: 1)
            if tpl.waitForExistence(timeout: 4) { tpl.tap() }
        }
        usleep(500_000)
        tap("edit.tab.stickers")
        tap("deco.tab.funny")
        tap("deco.item.a.crown")
        tap("edit.tab.effects")
        tap("fx.motion.snow")
        tap("fx.develop")
        let withFrame = el("export.frame")
        if withFrame.waitForExistence(timeout: 4) { withFrame.tap() }
        sleep(1)
        shot("f1_framed_\(name)")
        tap("deco.save")
        XCTAssertTrue(el("video.saving").waitForExistence(timeout: 30), "export progress shows")
        let done = el("deco.saved").waitForExistence(timeout: 1500) || !el("edit.auto").exists
        XCTAssertFalse(el("video.export.error").exists, "no export error")
        XCTAssertTrue(done, "framed \(name) video saved")
        XCTAssertEqual(app.state, .runningForeground, "still running after the framed save")
        sleep(3)
        shot("f2_saved_\(name)")
    }

    /// Build 60 (owner: taps and sections feel heavy): wall-clock from an XCUITest tap to the result on screen
    /// (album open, album close, grid <-> wall, print open). Includes XCUITest's own tap + query overhead
    /// (~100-300 ms on the CI simulator), so these are upper bounds; the main-thread lag probe is printed too.
    func testSectionTiming() {
        launch(["-scene", "roll", "-demo-roll", "20"])
        XCTAssertTrue(el("roll.item.0").waitForExistence(timeout: 240), "album opens with the demo roll")
        sleep(2)
        func timed(_ id: String, until target: String, _ ok: @escaping (XCUIElement) -> Bool = { $0.exists }) -> Int {
            let e = el(id); XCTAssertTrue(e.waitForExistence(timeout: 20), "missing \(id)")
            let t = el(target); let t0 = Date()
            e.tap()
            while Date().timeIntervalSince(t0) < 15, !ok(t) { usleep(20_000) }
            return Int(Date().timeIntervalSince(t0) * 1000)
        }
        var close: [Int] = [], open: [Int] = [], wall: [Int] = [], grid: [Int] = [], detail: [Int] = []
        for _ in 0..<3 {
            wall.append(timed("roll.wallToggle", until: "wall.item.0"))
            grid.append(timed("roll.wallToggle", until: "roll.item.0"))
            close.append(timed("roll.close", until: "btn.shutter") { $0.isHittable })
            sleep(1)
            open.append(timed("btn.roll", until: "roll.item.0"))
            sleep(1)
        }
        detail.append(timed("roll.item.0", until: "roll.fav"))
        let med: ([Int]) -> Int = { $0.sorted()[$0.count / 2] }
        print("PERF_METRICS section_ms album_open=\(open) album_close=\(close) to_wall=\(wall) to_grid=\(grid) print_open=\(detail) median_open=\(med(open)) median_close=\(med(close)) median_toggle=\(med(wall + grid))")
        let probe = el("qa.engine")
        if probe.exists { print("PERF_METRICS section_engine \(probe.value as? String ?? "")") }
    }

    /// Build 60 (owner recording, build 59: toggling grid <-> wall turned tiles white and swapped them): the album
    /// with 20 prints keeps the same order and a picture on every tile across 5 round trips; album open timing.
    func testAlbumToggleStable() {
        launch(["-scene", "roll", "-demo-roll", "20"])
        XCTAssertTrue(el("roll.item.0").waitForExistence(timeout: 240), "album opens with the demo roll")
        sleep(2)
        func grid() -> [String] {
            (0..<6).compactMap { i -> String? in let e = el("roll.item.\(i)"); return e.exists ? (e.value as? String ?? "") : nil }
        }
        let first = grid()
        XCTAssertGreaterThanOrEqual(first.count, 3, "grid tiles visible")
        XCTAssertFalse(first.contains { $0.hasSuffix(":none") }, "no blank tile after the first load: \(first)")
        for round in 1...5 {
            tap("roll.wallToggle")
            XCTAssertTrue(el("wall.item.0").waitForExistence(timeout: 10), "wall shows (round \(round))")
            let w0 = el("wall.item.0").value as? String ?? ""
            XCTAssertEqual(w0, first.first, "wall starts with the same print (round \(round))")
            tap("roll.wallToggle")
            XCTAssertTrue(el("roll.item.0").waitForExistence(timeout: 10), "grid back (round \(round))")
            let again = grid()
            XCTAssertEqual(again, first, "grid order and pictures unchanged after round \(round)")
        }
        shot("a1_grid_after_toggles")
        // album open timing: close, reopen, time to the first tile with its picture
        tap("roll.close")
        XCTAssertTrue(el("btn.roll").waitForExistence(timeout: 20))
        let t0 = Date()
        tap("btn.roll")
        let e = el("roll.item.0")
        _ = e.waitForExistence(timeout: 30)
        while Date().timeIntervalSince(t0) < 30, !((e.value as? String ?? "").hasSuffix(":img")) { usleep(50_000) }
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        print("PERF_METRICS album_open_ms=\(ms) prints=20")
        XCTAssertLessThan(ms, 8000, "album opens in time")
    }

    /// Build 60 (owner: build 57 crashed on launch right after a killed video save): a framed full-size save is
    /// killed mid-way, then Lahza opens again (album kept, plus a planted empty clip, an unreadable index entry and
    /// a half-written export): the camera comes up, the album opens and the earlier prints are still there.
    func testRelaunchAfterKilledSave() {
        launch(["-scene", "decorate-video", "--demo-export", "--demo-full-short"])
        XCTAssertTrue(el("edit.auto").waitForExistence(timeout: 900), "video editor opens on the full-size clip")
        tap("edit.tab.templates")
        let tpl = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'edit.template.'")).element(boundBy: 1)
        if tpl.waitForExistence(timeout: 4) { tpl.tap() }
        let withFrame = el("export.frame")
        if withFrame.waitForExistence(timeout: 4) { withFrame.tap() }
        tap("deco.save")
        XCTAssertTrue(el("video.saving").waitForExistence(timeout: 30), "export progress shows")
        sleep(4)
        app.terminate()
        // relaunch without --reset: the album is kept
        app.launchArguments = ["--ui-testing", "--demo", "--onboarded", "--qa-plant-broken",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 90), "Lahza opens again")
        XCTAssertTrue(el("btn.shutter").waitForExistence(timeout: 240), "camera ready after the killed save")
        shot("k1_relaunch")
        tap("btn.roll")
        XCTAssertTrue(el("roll.item.0").waitForExistence(timeout: 120), "the album opens and keeps its prints")
        shot("k2_album")
        sleep(3)
        XCTAssertEqual(app.state, .runningForeground, "still running with the album open")
    }

    /// Build 54: full-size exports of the owner's recipe (1080p60 10 s, also through the build 47-53 loop for before /
    /// after), 4K, HLG HDR, every speed x moving sticker x 8mm combo, and the camera's recorder for 90 s, with peak
    /// memory per run (the app's bench: -scene export-bench). Results print as VEXP_ lines.
    func testVideoExportBench() { runBench("owner,4k,hdr,matrix,rec") }

    /// Build 54 (owner: "a 1 hour video, will it crash?"): the same exports on a 30 s clip and a 30 min clip (same frame
    /// count): memory must not grow with length.
    func testVideoExportLong() { runBench("long") }

    private func runBench(_ set: String) {
        launch(["-scene", "export-bench", "-bench", set])
        let probe = el("qa.bench")
        XCTAssertTrue(probe.waitForExistence(timeout: 20), "bench probe")
        var v = ""
        let start = Date()
        while Date().timeIntervalSince(start) < 1500 {  // 25 min per set: one slow set never eats the whole CI job
            v = value("qa.bench")
            if v.hasPrefix("done") { break }
            sleep(5)
        }
        print("VEXP_RESULT \(set) \(v)")
        XCTAssertTrue(v.hasPrefix("done pass"), "bench finished: \(v)")
        XCTAssertTrue(v.contains("fail 0"), "every full-size export saved: \(v)")
        XCTAssertEqual(app.state, .runningForeground, "still running after every export")
    }

    /// Build 42: video extras (speed, moving stickers, developing, 8mm + projector) burn into the export; the clip then
    /// opens as a flipbook, which saves too; video prints play live on the album board.
    func testVideoEffects() {
        launch(["-scene", "decorate-video", "--demo-export", "--live-prints"])
        XCTAssertTrue(el("edit.auto").waitForExistence(timeout: 45), "video editor opens")
        tap("edit.tab.effects")
        tap("fx.speed.boomerang")
        tap("fx.motion.snow")
        tap("fx.develop")
        tap("fx.8mm")
        tap("fx.projector")
        sleep(2)
        XCTAssertTrue(el("fx.speed.boomerang").isSelected, "boomerang on")
        shot("x1_effects")
        tap("edit.tab.filters")
        XCTAssertTrue(el("edit.filter.8mm").waitForExistence(timeout: 3), "8mm is a video filter")
        shot("x2_8mm")
        tap("deco.save")
        let done = el("deco.saved").waitForExistence(timeout: 300) || !el("edit.auto").exists
        XCTAssertTrue(done, "video with effects saved")
        sleep(3)
        shot("x3_saved")
        tap("roll.flipbook")
        XCTAssertTrue(el("flip.stack").waitForExistence(timeout: 8), "flipbook opens")
        sleep(3)
        let stack = el("flip.stack")
        stack.swipeLeft(velocity: 300)
        sleep(1)
        shot("x4_flipbook")
        tap("flip.save")
        XCTAssertTrue(el("flip.saved").waitForExistence(timeout: 180), "flipbook saved")
        tap("flip.close")
        sleep(1)
        let close = el("roll.detail.close")
        if close.waitForExistence(timeout: 4) { close.tap() }
        sleep(3)
        shot("x5_album_live")
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testDecorate() {
        launch()
        tap("btn.shutter")
        sleep(7)
        tap("btn.roll")
        tap("roll.item.0")
        tap("roll.decorate")
        XCTAssertTrue(el("deco.view").waitForExistence(timeout: 5), "sticker editor opens")
        sleep(1)
        tap("edit.tab.stickers")
        tap("deco.tab.funny")
        tap("deco.item.a.glasses")
        tap("deco.item.a.crown")
        tap("deco.tab.hearts")
        tap("deco.item.a.heart")
        tap("deco.tab.words")
        tap("deco.item.a.bubble.wow")
        tap("deco.tab.emoji")
        let firstEmoji = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'deco.item.e.'")).firstMatch
        if firstEmoji.waitForExistence(timeout: 3) { firstEmoji.tap(); usleep(300_000) }
        for i in 0..<5 { XCTAssertTrue(el("deco.sticker.\(i)").waitForExistence(timeout: 3), "sticker \(i) placed") }
        // move the last one, then pinch + twist it (two-finger gestures act on the selected sticker)
        let s4 = el("deco.sticker.4")
        if s4.exists {
            s4.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.15, thenDragTo: s4.coordinate(withNormalizedOffset: CGVector(dx: -1.2, dy: -1.6)))
            usleep(400_000)
            s4.pinch(withScale: 1.5, velocity: 1.5)
            s4.rotate(0.5, withVelocity: 1.0)
        }
        sleep(1)
        shot("22_decorate")
        tap("deco.delete")
        sleep(1)
        XCTAssertFalse(el("deco.sticker.4").exists, "removed")
        tap("deco.save")
        // build 28: the full-size render can take a few seconds on CI; the toast shows 1.2 s, then the editor closes
        let savedOrClosed = el("deco.saved").waitForExistence(timeout: 15) || !el("edit.auto").exists
        XCTAssertTrue(savedOrClosed, "saved")
        sleep(2)
        let close = el("roll.detail.close")
        if close.waitForExistence(timeout: 4) { close.tap() }
        // build 10+: the decorated print replaces its plain one (one print per shot)
        XCTAssertTrue(el("roll.item.0").waitForExistence(timeout: 4), "the decorated print is in the album")
        XCTAssertFalse(el("roll.item.1").exists, "no second copy")
        shot("23_album_decorated")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Customize: presets, a part tab, a swatch, a body shape, done.
    func testCustomize() {
        launch()
        openDrawer()
        tap("btn.customize")
        XCTAssertTrue(el("customize.view").waitForExistence(timeout: 5), "customize opens")
        sleep(2)
        // build 18: the strip opens centred on the current camera; bring Mint into view like a person would
        reveal("customize.preset.mint", in: "customize.presets")
        tap("customize.preset.mint")
        sleep(1)
        shot("19_customize")
        tap("customize.tab.bezel")
        tap("customize.swatch.3")
        sleep(2)
        XCTAssertTrue(el("customize.shape.block").waitForExistence(timeout: 20), "shape buttons on screen")
        tapPoint("customize.shape.block")
        sleep(1)
        shot("20_customize_custom")
        XCTAssertTrue(el("customize.done").waitForExistence(timeout: 20))
        tapPoint("customize.done")
        XCTAssertTrue(el("btn.shutter").waitForExistence(timeout: 5))
        sleep(1)
        shot("21_camera_custom")
        XCTAssertEqual(app.state, .runningForeground)
    }

    private func checkLayout(_ ids: [String], name: String) {
        let screen = app.windows.firstMatch.frame
        var frames: [(String, CGRect)] = []
        for id in ids {
            let e = el(id)
            XCTAssertTrue(e.waitForExistence(timeout: 6), "missing \(id)")
            guard e.exists else { continue }
            let f = e.frame
            XCTAssertTrue(screen.insetBy(dx: -1, dy: -1).contains(f), "\(id) leaves the screen: \(f) in \(screen)")
            frames.append((id, f))
        }
        for i in 0..<frames.count {
            for j in (i + 1)..<frames.count {
                // 5 pt grace: hit areas of the flip toggle and Look dial are padded beyond their drawn edges
                let a = frames[i].1.insetBy(dx: 5, dy: 5), b = frames[j].1.insetBy(dx: 5, dy: 5)
                XCTAssertFalse(a.intersects(b), "\(frames[i].0) \(frames[i].1) overlaps \(frames[j].0) \(frames[j].1)")
            }
        }
        var report = "screen \(screen)\n"
        for (id, f) in frames { report += "\(id) \(f)\n" }
        let a = XCTAttachment(string: report)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testSelfTimer() {
        launch(["-timer", "3"])
        let start = Int(value("btn.roll")) ?? 0
        tap("btn.shutter")
        XCTAssertTrue(el("vf.countdown").waitForExistence(timeout: 2), "self-timer countdown should show")
        shot("07_timer")
        sleep(5)
        XCTAssertEqual(Int(value("btn.roll")), start + 1, "self-timer fires the shutter")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Drag the settings list until the element is on screen (a swipe down at the top would close the sheet).
    private func scrollHub(to id: String) {
        // swipe the list itself (a press-and-drag could land as a tap on a row and open it)
        let e = el(id)
        let list = app.scrollViews.firstMatch
        for _ in 0..<12 {
            if e.exists && e.isHittable { return }
            let win = app.windows.firstMatch.frame
            if e.exists && e.frame.midY < win.midY { list.swipeDown(velocity: 700) } else { list.swipeUp(velocity: 700) }
            usleep(600_000)
        }
    }

    func testSheets() {
        launch()
        openDrawer()
        tap("btn.settings")
        XCTAssertTrue(el("hub.capture").waitForExistence(timeout: 5), "settings hub")
        XCTAssertFalse(el("hub.customize").exists, "no Customize row (it is in PRO)")
        XCTAssertFalse(el("hub.styles").exists, "no Styles row (looks are in PRO)")
        shot("08_settings")
        tap("hub.capture")
        let f = el("picker.format")
        if f.waitForExistence(timeout: 3) { f.buttons.element(boundBy: 1).tap(); usleep(250_000); f.buttons.element(boundBy: 0).tap() }
        tapIfPresent("toggle.hdr"); tapIfPresent("toggle.hdr")
        shot("08b_capture")
        tap("hub.back")
        tap("hub.controls")
        for t in ["toggle.sounds", "toggle.haptics"] {
            let e = el(t)
            if e.waitForExistence(timeout: 3) { e.tap(); usleep(200_000); e.tap() }
        }
        tap("ctl.test")
        tap("hub.back")
        tap("hub.guide")
        XCTAssertTrue(el("guide.diagram").waitForExistence(timeout: 4))
        shot("08d_guide")
        tap("hub.back")
        // build 40: the new Settings (camera header, grouped cards, new rows)
        XCTAssertTrue(el("hub.changeCamera").waitForExistence(timeout: 4), "Change camera in the header")
        XCTAssertTrue(el("settings.launchCamera").exists, "Start with camera")
        scrollHub(to: "toggle.dateStamp")
        XCTAssertTrue(el("toggle.autoSave").exists, "Save to Photos")
        shot("08f_settings_mid")
        scrollHub(to: "settings.reset")
        XCTAssertTrue(el("hub.shortcuts").exists, "Shortcuts card")
        XCTAssertTrue(el("about.whatsNew").exists, "What's New")
        shot("08g_settings_bottom")
        tap("hub.shortcuts")
        XCTAssertTrue(el("shortcuts.sheet").waitForExistence(timeout: 4), "Shortcuts sheet")
        shot("08h_shortcuts")
        tap("shortcuts.close")
        tap("about.whatsNew")
        XCTAssertTrue(el("info.sheet").waitForExistence(timeout: 4), "What's New sheet")
        shot("08i_whatsnew")
        tap("info.close")
        scrollHub(to: "hub.achievements")
        tap("hub.achievements")
        shot("08e_achievements")
        tap("hub.back")
        // bring Replay intro on screen
        scrollHub(to: "settings.replay")
        tap("settings.replay")
        XCTAssertTrue(el("intro.view").waitForExistence(timeout: 5), "Replay intro should open the intro")
        XCTAssertFalse(el("intro.skip").exists, "no skip button")
        sleep(3)
        shot("09_replay")
        let confirm = el("intro.confirm")
        XCTAssertTrue(confirm.waitForExistence(timeout: 45), "colour step after the build")
        confirm.tap()
        XCTAssertTrue(el("btn.shutter").waitForExistence(timeout: 25))
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testRoll() {
        launch()
        tap("btn.shutter")
        sleep(2)
        tap("btn.shutter")
        sleep(7)
        tap("btn.roll")
        shot("10_album")
        tap("roll.filter")
        tap("roll.filter")
        tap("roll.item.0")
        shot("11_print_detail")
        tap("roll.fav")
        tap("roll.delete")
        let confirm = app.buttons["roll.delete.confirm"].firstMatch
        let byLabel = app.buttons["Remove from album"].firstMatch
        if confirm.waitForExistence(timeout: 3) { confirm.tap() } else if byLabel.waitForExistence(timeout: 2) { byLabel.tap() }
        usleep(500_000)
        let close = el("roll.detail.close")
        if close.waitForExistence(timeout: 3) { close.tap() }
        tap("roll.close")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Health audit: the print viewer decodes off the main thread; the print and the "Photo only" picture both show,
    /// and switching between them and paging stays responsive.
    func testViewerPhotoOnly() {
        launch()
        tap("btn.shutter")
        sleep(2)
        tap("btn.shutter")
        sleep(7)
        tap("btn.roll")
        tap("roll.item.0")
        XCTAssertTrue(el("print.out").exists || el("roll.detail.close").waitForExistence(timeout: 4), "viewer open")
        tap("export.photo")
        XCTAssertTrue(el("roll.detail.photoOnly").waitForExistence(timeout: 4), "photo only picture shows")
        shot("health_photo_only")
        app.swipeLeft()
        app.swipeRight()
        tap("export.frame")
        XCTAssertFalse(el("roll.detail.photoOnly").waitForExistence(timeout: 1.5), "back to the whole print")
        tap("roll.detail.close")
        tap("roll.close")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Health audit screenshots: Settings at a large accessibility text size (Settings caps it at 1.6x) and the
    /// album with a print open in the viewer.
    func testHealthShots() {
        launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL", "-scene", "settings"])
        sleep(3)
        shot("health_settings_large")
        app.swipeUp()
        sleep(1)
        shot("health_settings_large_2")
        app.terminate()
        launch(["-scene", "roll"])
        // the demo roll is seeded first, then the album opens (slow on a cold CI simulator)
        _ = el("roll.item.0").waitForExistence(timeout: 25)
        tap("roll.item.0")
        sleep(3)
        shot("health_album_print_open")
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testArabicAndOnboarding() {
        launch(["--skip-intro"], lang: "ar", onboarded: false)
        sleep(1)
        shot("12_welcome_ar")
        tap("onb.begin")
        sleep(2)
        shot("13_camera_ar")
        tap("dial.look")
        openDrawer()
        tap("toggle.auto")
        tap("knob.focus")
        shot("14_drawer_ar")
        closeDrawer()
        tap("btn.shutter")
        sleep(2)
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// First launch plays the 3D intro (no skip, no permission prompts): build, choose a colourway (it confirms
    /// itself when its ring runs out), finale. 20 s. The camera opens in the colourway picked.
    func testIntro() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        launch(onboarded: false)
        XCTAssertTrue(el("intro.view").waitForExistence(timeout: 5), "intro should play on first launch")
        XCTAssertFalse(el("intro.skip").exists, "no skip button")
        XCTAssertFalse(el("intro.perm.camera").exists, "no permission checklist")
        sleep(3)
        XCTAssertEqual(springboard.alerts.count, 0, "no system alert during the build")
        shot("15_intro_build")
        // (in UI tests the choose step waits for the tap; the 20 s timing is measured from the app's own
        // intro log in the recording step, because the test runner stalls the app while it reads the screen)
        let confirm = el("intro.confirm")
        XCTAssertTrue(confirm.waitForExistence(timeout: 60), "choose your camera step")
        // build 16+: the picker opens on the camera the video assembled; step to Lilac with the chevrons
        let card = el("intro.card.lilac")
        for _ in 0..<30 where !(card.exists && (card.value as? String) == "selected") {   // carousel builds cards lazily
            let next = el("intro.next")
            guard next.exists, next.isEnabled else { break }
            next.tap(); usleep(450_000)
        }
        XCTAssertTrue(card.waitForExistence(timeout: 3), "lilac card reachable")
        XCTAssertEqual(card.value as? String, "selected", "lilac picked")
        sleep(2)
        XCTAssertEqual(springboard.alerts.count, 0, "no system alert while choosing")
        shot("15b_intro_choose")
        confirm.tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: el("intro.view"))
        waitForExpectations(timeout: 60)
        XCTAssertTrue(el("btn.shutter").waitForExistence(timeout: 5), "camera after the intro")
        sleep(1)
        XCTAssertEqual(value("camera.theme"), "lilac", "the camera opens in the colourway picked in the intro")
        shot("15d_camera_lilac")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Build 17 (owner: the viewfinder coach never went away): Got it hides it, and it stays gone after a relaunch.
    func testCoachDismiss() {
        launch(["--coach"])
        let coach = el("vf.coach")
        XCTAssertTrue(coach.waitForExistence(timeout: 6), "coach shows on the first camera open")
        shot("40_coach")
        tap("vf.coach.ok")
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: el("vf.coach"))
        waitForExpectations(timeout: 3)
        XCTAssertTrue(el("btn.shutter").exists)
        app.terminate()
        // relaunch WITHOUT --reset: the "seen" flag must survive
        app.launchArguments = ["--ui-testing", "--demo", "--onboarded", "--coach", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        XCTAssertTrue(el("btn.shutter").waitForExistence(timeout: 8))
        sleep(2)
        XCTAssertFalse(el("vf.coach").exists, "coach stays gone after relaunch")
        // and not behind the PRO panel either
        openDrawer()
        XCTAssertFalse(el("vf.coach").exists, "no coach with the PRO panel open")
        shot("41_coach_gone")
    }

    /// Build 18: the album board and the print frame follow the selected camera.
    func testThemedBoard() {
        launch(["-theme", "horror"])
        tap("btn.shutter")
        sleep(6)
        tap("btn.roll")
        XCTAssertTrue(el("roll.item.0").waitForExistence(timeout: 6), "print in the album")
        sleep(1)
        shot("42_board_horror")
        let board = el("roll.board")
        if board.exists { XCTAssertEqual(board.value as? String, "horror", "board follows the camera") }
        tap("roll.close")
        XCTAssertEqual(app.state, .runningForeground)
    }

    // MARK: photo fun (write on the print, photo booth, double exposure)

    func testWriteOnPrint() {
        launch()
        tap("btn.shutter")
        sleep(8)
        tap("btn.roll")
        tap("roll.item.0")
        tap("roll.write")
        let canvas = el("ink.canvas")
        XCTAssertTrue(canvas.waitForExistence(timeout: 5), "writing editor opens")
        // ink bar v2: 13 inks + any colour + three nibs; pick Gold (off screen on SE: scroll the bar) and Bold
        XCTAssertTrue(el("ink.picker").waitForExistence(timeout: 3), "any-colour swatch in the bar")
        XCTAssertTrue(el("ink.width.1").isSelected, "medium nib by default")
        reveal("ink.color.11", in: "ink.palette")
        tap("ink.color.11")
        XCTAssertTrue(el("ink.color.11").isSelected, "gold picked")
        tap("ink.width.2")
        XCTAssertTrue(el("ink.width.2").isSelected, "bold nib picked")
        XCTAssertFalse(el("ink.width.1").isSelected, "one nib at a time")
        // a stroke across the bottom border (the print's thick bottom margin is the last ~16% of its height)
        let a = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.92))
        let b = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.9))
        a.press(forDuration: 0.1, thenDragTo: b)
        usleep(400_000)
        XCTAssertEqual(value("ink.canvas"), "1", "one stroke on the border")
        XCTAssertEqual(value("ink.last"), "0.80,0.63,0.25 0.0180", "stroke keeps the gold ink (RGBA) and the bold nib")
        shot("50a_ink_gold_bold")
        // a stroke on the photo itself is ignored
        let c = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3))
        let d = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.4))
        c.press(forDuration: 0.1, thenDragTo: d)
        usleep(400_000)
        XCTAssertEqual(value("ink.canvas"), "1", "no ink on the photo")
        a.press(forDuration: 0.1, thenDragTo: b)
        tap("ink.undo")
        XCTAssertEqual(value("ink.canvas"), "1", "undo removes the last stroke")
        shot("50_ink_editor")
        tap("ink.done")
        sleep(1)
        XCTAssertTrue(el("print.ink").waitForExistence(timeout: 4), "the handwriting shows on the print")
        shot("51_ink_print")
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testPhotoBooth() {
        launch(["-shotMode", "booth"])
        let start = Int(value("btn.roll")) ?? 0
        XCTAssertTrue(el("vf.funBadge").waitForExistence(timeout: 4), "booth badge on the glass")
        tap("btn.shutter")
        XCTAssertTrue(el("vf.countdown").waitForExistence(timeout: 2), "booth counts down")
        sleep(6)
        shot("52_booth_mid")
        XCTAssertEqual(Int(value("btn.roll")), start, "no print until the strip is done")
        sleep(10)
        XCTAssertEqual(Int(value("btn.roll")), start + 1, "four shots make one strip print")
        shot("53_booth_strip")
        sleep(6)
        tap("btn.roll")
        tap("roll.item.0")
        sleep(1)
        shot("54_booth_detail")
        XCTAssertFalse(el("roll.write").exists, "no writing on a strip")
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testDoubleExposure() {
        launch(["-shotMode", "double"])
        let start = Int(value("btn.roll")) ?? 0
        tap("btn.shutter")
        sleep(2)
        XCTAssertEqual(Int(value("btn.roll")), start, "the first exposure makes no print")
        XCTAssertEqual(value("vf.funBadge"), "1/2", "waiting for the second exposure")
        shot("55_double_ghost")
        tap("btn.shutter")
        sleep(2)
        XCTAssertEqual(Int(value("btn.roll")), start + 1, "two exposures make one print")
        shot("56_double_print")
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testShotModeCycle() {
        launch()
        openDrawer()
        tap("btn.shotMode")
        XCTAssertEqual(value("btn.shotMode"), "booth")
        tap("btn.shotMode")
        XCTAssertEqual(value("btn.shotMode"), "double")
        shot("57_mode_double")
        tap("btn.shotMode")
        XCTAssertEqual(value("btn.shotMode"), "single")
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testFilmPack() {
        launch(["--film-pack", "-packLeft", "1"])
        XCTAssertEqual(value("vf.filmPack"), "1", "one print left in the pack")
        let start = Int(value("btn.roll")) ?? 0
        tap("btn.shutter")
        sleep(7)
        XCTAssertEqual(value("vf.filmPack"), "0", "the pack is empty")
        XCTAssertEqual(Int(value("btn.roll")), start + 1)
        tap("btn.shutter")
        XCTAssertTrue(el("vf.newPack").waitForExistence(timeout: 2), "a new pack slides in")
        shot("58_new_pack")
        sleep(2)
        XCTAssertEqual(value("vf.filmPack"), "10", "a fresh pack of 10")
        XCTAssertEqual(Int(value("btn.roll")), start + 1, "loading a pack takes no picture")
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testNoFilmPackByDefault() {
        launch()
        XCTAssertFalse(el("vf.filmPack").exists, "no pack counter with packs off")
        let start = Int(value("btn.roll")) ?? 0
        tap("btn.shutter")
        sleep(3)
        XCTAssertEqual(Int(value("btn.roll")), start + 1)
    }

    func testTimeCapsule() {
        launch(["--capsule-quick"])
        tap("btn.shutter")
        sleep(7)
        tap("btn.roll")
        tap("roll.item.0")
        tap("roll.capsule")
        tap("capsule.week")
        shot("59_capsule_sheet")
        tap("capsule.seal")
        sleep(1)
        XCTAssertTrue(el("print.sealed").waitForExistence(timeout: 4), "the print is sealed")
        XCTAssertTrue(el("roll.sealedNote").exists, "sealed note instead of the actions")
        XCTAssertFalse(el("roll.write").exists, "no writing on a sealed print")
        shot("60_capsule_sealed")
        tap("roll.detail.close")
        shot("61_capsule_grid")
        sleep(9)
        tap("roll.item.0")
        sleep(1)
        XCTAssertFalse(el("print.sealed").exists, "the capsule opens on its date")
        XCTAssertTrue(el("roll.write").exists, "an opened print has its actions back")
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testMemoryWall() {
        launch()
        tap("btn.shutter")
        sleep(3)
        tap("btn.shutter")
        sleep(7)
        tap("btn.roll")
        tap("roll.wallToggle")
        XCTAssertTrue(el("roll.wall").waitForExistence(timeout: 4), "the memory wall shows")
        let item = el("wall.item.0")
        XCTAssertTrue(item.waitForExistence(timeout: 4))
        let before = item.frame.midX
        let from = item.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let to = from.withOffset(CGVector(dx: before > 200 ? -110 : 110, dy: 60))
        from.press(forDuration: 0.05, thenDragTo: to)
        sleep(1)
        let after = el("wall.item.0").frame.midX
        XCTAssertGreaterThan(abs(after - before), 60, "the print moved")
        shot("62_wall_cork")
        tap("wall.surface")
        XCTAssertEqual(value("wall.surface"), "fridge")
        shot("63_wall_fridge")
        tap("roll.close")
        tap("btn.roll")
        XCTAssertTrue(el("roll.wall").waitForExistence(timeout: 4), "the album remembers the wall")
        let again = el("wall.item.0").frame.midX
        XCTAssertLessThan(abs(again - after), 6, "the print stays where it was hung")
        tap("wall.item.0")
        XCTAssertTrue(el("roll.detail.close").waitForExistence(timeout: 4), "tap opens the print")
        XCTAssertEqual(app.state, .runningForeground)
    }

    // MARK: photo <-> video switching (owner 2026-12-11: the viewfinder froze and the sounds went)

    private func engineState() -> [String: String] {
        var out: [String: String] = [:]
        for part in value("qa.engine").split(separator: " ") {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2 { out[String(kv[0])] = String(kv[1]) }
        }
        return out
    }

    private func frames() -> Int { Int(engineState()["frames"] ?? "") ?? -1 }

    /// The viewfinder is live: frames keep arriving and no switch cover is left on the glass.
    private func assertLive(_ step: String, _ file: StaticString = #filePath, _ line: UInt = #line) {
        let a = frames()
        sleep(2)
        let st = engineState()
        let b = Int(st["frames"] ?? "") ?? -1
        XCTAssertGreaterThan(b, a + 5, "viewfinder frozen after \(step) (\(a) -> \(b))", file: file, line: line)
        XCTAssertEqual(st["switching"], "0", "switch cover left on after \(step)", file: file, line: line)
    }

    /// Build 61 (owner, build 60: "the camera didn't work" - selfie sideways, black viewfinder on switches):
    /// the camera opens live, flips to the selfie camera and back with no switch cover left on the glass, and
    /// takes a photo with each camera (VISTAMP camera system; the angle table itself is CaptureAngleTests).
    func testFlipAndShootBothCameras() {
        launch()
        XCTAssertTrue(el("qa.engine").waitForExistence(timeout: 6), "engine probe")
        assertLive("launch")
        let flip = el("toggle.flip")
        XCTAssertTrue(flip.waitForExistence(timeout: 5), "camera flip switch")
        for (i, side) in ["selfie", "back"].enumerated() {
            flip.tap()
            var settled = false
            for _ in 0..<40 where !settled { settled = engineState()["switching"] == "0"; if !settled { usleep(100_000) } }
            XCTAssertTrue(settled, "switch to the \(side) camera never finished")
            assertLive("flip to \(side)")
            XCTAssertEqual(engineState()["onscreen"], "1", "live picture on screen after flip to \(side)")
            let shutter = el("btn.shutter")
            XCTAssertTrue(shutter.waitForExistence(timeout: 5))
            shutter.tap()
            XCTAssertTrue(el("print.out").waitForExistence(timeout: 8), "photo with the \(side) camera")
            shot("61_flip_\(i)_\(side)")
            sleep(3)
        }
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Photo -> video -> photo, eight times, quickly and slowly: every tap answers at once (the toggle flips
    /// within 1 s, the main thread is never blocked), the viewfinder stays live, sounds keep firing, and the app
    /// can still record a clip and take a photo afterwards.
    func testModeToggleStaysLive() {
        launch()
        XCTAssertTrue(el("qa.engine").waitForExistence(timeout: 6), "engine probe")
        assertLive("launch")
        let sw = el("switch.capture")
        XCTAssertTrue(sw.waitForExistence(timeout: 4))
        // Build 55: XCUITest's tap() itself waits for the app's animations to settle (2-4 s per tap on the CI
        // simulator's software renderer), and XCTNSPredicateExpectation polls about once a second, so wall-clock
        // timing around tap() measured the test harness, not the app. The app now measures its own main thread
        // (MainLag, 16 ms pings): the worst stall in the second after each toggle is what a person would feel.
        var tapMs: [Int] = [], flipMs: [Int] = []
        for i in 0..<8 {
            let before = value("switch.capture")
            let feelBefore = value("qa.feel")
            let t0 = Date()
            sw.tap()
            tapMs.append(Int(Date().timeIntervalSince(t0) * 1000))
            var flipped = false
            for _ in 0..<60 where !flipped { flipped = value("switch.capture") != before; if !flipped { usleep(50_000) } }
            flipMs.append(Int(Date().timeIntervalSince(t0) * 1000))
            XCTAssertTrue(flipped, "toggle \(i) never flipped")
            XCTAssertLessThan(Date().timeIntervalSince(t0), 8, "toggle \(i) slow even for the simulator")
            XCTAssertNotEqual(value("qa.feel"), feelBefore, "toggle \(i) played no sound/haptic")
            if i % 3 == 2 { assertLive("toggle \(i)") } else { usleep(i % 2 == 0 ? 150_000 : 600_000) }
        }
        sleep(2) // let the last toggles' 1 s windows close
        let lag = engineState()["toggle"] ?? ""  // count/median stall/max stall/median busy (ms)
        print("TOGGLE_TIMING tap_ms=\(tapMs) flip_ms=\(flipMs) main_thread=\(lag) engine=\(value("qa.engine"))")
        let f = lag.split(separator: "/").compactMap { Int($0) }
        XCTAssertEqual(f.count, 4, "main-thread probe missing")
        if f.count == 4 {
            XCTAssertGreaterThanOrEqual(f[0], 6, "probe saw the toggles")
            XCTAssertLessThan(f[2], 400, "a toggle blocked the main thread for \(f[2]) ms")
        }
        // end in video, then prove it still works end to end
        if value("switch.capture") != "Video" { sw.tap(); usleep(500_000) }
        XCTAssertEqual(value("switch.capture"), "Video")
        XCTAssertEqual(engineState()["mode"], "video")
        assertLive("final video")
        shot("60_video_after_toggles")
        tap("btn.shutter")         // record
        sleep(2)
        XCTAssertEqual(value("led.rec"), "On", "recording started")
        assertLive("recording")
        tap("btn.shutter")         // stop
        sleep(3)
        XCTAssertFalse(el("led.rec").exists && value("led.rec") == "On", "recording stopped") // the lamp is only built while recording
        tap("switch.capture")
        XCTAssertEqual(value("switch.capture"), "Photo")
        assertLive("back to photo")
        XCTAssertEqual(engineState()["recoveries"], "0", "the watchdog had to restart the session")
        XCTAssertEqual(app.state, .runningForeground)
    }


    // MARK: camera switching heat (owner 2026-12-11: phone hot, app slow, viewfinder gone after switching cameras)

    /// 30 camera switches in Customize (funny, love, rage, luxury, royal in turn), then a colour edit (drawn body)
    /// and Done. Prints PERF_METRICS (memory footprint and CPU time over the 30 switches, from XCTest's own
    /// metrics) so builds can be compared, and checks the viewfinder is live and on screen afterwards.
    func testSwitchCamerasPerf() {
        launch(["-theme", "funny"])
        openDrawer()
        tap("btn.customize")
        XCTAssertTrue(el("customize.view").waitForExistence(timeout: 5), "customize opens")
        sleep(2)
        let ids = ["funny", "love", "rage", "luxury", "royal"]
        for id in ids { reveal("customize.preset.\(id)", in: "customize.presets"); if el("customize.preset.\(id)").isHittable { break } }
        let opts = XCTMeasureOptions()
        opts.iterationCount = 1
        var tapsMs: [Double] = []
        measure(metrics: [XCTMemoryMetric(application: app), XCTCPUMetric(application: app), XCTClockMetric()], options: opts) {
            for i in 0..<30 {
                let e = el("customize.preset.\(ids[(i + 1) % ids.count])")
                let t0 = Date()
                if e.exists { e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
                tapsMs.append(Date().timeIntervalSince(t0) * 1000)
                usleep(250_000)
            }
            sleep(2)
        }
        let sorted = tapsMs.sorted()
        print("PERF_METRICS taps=\(tapsMs.count) tap_ms_median=\(Int(sorted[sorted.count / 2])) tap_ms_max=\(Int(sorted.last ?? 0)) engine=\(value("qa.engine"))")
        XCTAssertEqual(app.state, .runningForeground)
        // a colour edit turns the camera into a drawn body (the view under the live picture is rebuilt)
        tap("customize.tab.body")
        tapIfPresent("customize.swatch.2")
        sleep(1)
        tapPoint("customize.done")
        XCTAssertTrue(el("btn.shutter").waitForExistence(timeout: 5))
        sleep(2)
        if el("qa.engine").exists {
            XCTAssertEqual(engineState()["onscreen"], "1", "the live picture has no Metal view on screen (black viewfinder)")
            assertLive("after Customize")
            print("PERF_METRICS after_done engine=\(value("qa.engine"))")
        }
        shot("61_after_customize_switches")
    }


    /// Build 55 (owner): photo / video is a slide switch on the body between the album and the selfie switch, not
    /// in the PRO drawer. 44 pt hit target, VoiceOver says "Photo" / "Video", clear of the album, selfie switch and
    /// shutter, works with the drawer closed, and is locked while recording.
    func testBodyModeSwitch() {
        launch()
        let sw = el("switch.capture")
        XCTAssertTrue(sw.waitForExistence(timeout: 6), "mode switch on the body")
        XCTAssertGreaterThanOrEqual(sw.frame.width, 44, "hit target width")
        XCTAssertGreaterThanOrEqual(sw.frame.height, 44, "hit target height")
        XCTAssertEqual(sw.label, "Photo")
        // build 66 (Instant Deck): the CAPTURE switch leads the switch row under the print slot, left of the CAMERA
        // switch and above the album well and the shutter
        let roll = el("btn.roll").frame, flip = el("toggle.flip").frame, shutter = el("btn.shutter").frame
        XCTAssertLessThan(sw.frame.maxY, roll.minY + 4, "clear of the album")
        XCTAssertLessThan(sw.frame.maxX, flip.minX + 2, "clear of the selfie switch")
        XCTAssertLessThan(sw.frame.maxY, shutter.minY + 4, "clear of the shutter")
        shot("62_body_switch_photo")
        sw.tap()
        let isVideo = NSPredicate(format: "label == %@", "Video")
        XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: isVideo, evaluatedWith: sw)], timeout: 1.5), .completed, "VoiceOver label Video")
        XCTAssertEqual(value("switch.capture"), "Video")
        sleep(1)
        shot("63_body_switch_video")
        // locked while recording
        tap("btn.shutter")
        sleep(1)
        sw.tap()
        XCTAssertEqual(value("switch.capture"), "Video", "no mode change while recording")
        tap("btn.shutter")
        sleep(2)
        sw.tap()
        XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "label == %@", "Photo"), evaluatedWith: sw)], timeout: 1.5), .completed)
        // gone from the drawer
        openDrawer()
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "switch.capture").count, 1, "only one mode switch")
        shot("64_drawer_without_switch")
        closeDrawer()
    }


    // MARK: idle power (build 55, owner: battery drain and heat with the app left open on the camera)

    /// 60 s untouched on the camera. Prints PERF_IDLE with XCTest's CPU / memory metrics for the minute (comparable
    /// between builds). On builds with the idle rest (probe present, rest after 30 s here) it also checks the camera
    /// rests, shows "Tap to wake", and comes back live on a touch.
    func testIdlePower() {
        launch(["-idleSeconds", "30"])
        sleep(2)
        let probe = el("qa.engine").exists
        var cpu: [String] = []
        let opts = XCTMeasureOptions()
        opts.iterationCount = 1
        measure(metrics: [XCTCPUMetric(application: app), XCTMemoryMetric(application: app), XCTClockMetric()], options: opts) {
            for _ in 0..<4 {
                if probe { cpu.append(engineState()["cpu"] ?? "?") }
                sleep(15)
            }
            if probe { cpu.append(engineState()["cpu"] ?? "?") }
        }
        print("PERF_IDLE cpu_ms_every_15s=\(cpu.joined(separator: ",")) engine=\(probe ? value("qa.engine") : "none")")
        guard probe else { return }
        XCTAssertEqual(engineState()["asleep"], "1", "the camera rests after 30 s untouched")
        XCTAssertTrue(el("vf.sleep").exists, "Tap to wake cover")
        shot("65_idle_rest")
        el("vf.sleep").tap()
        sleep(2)
        XCTAssertEqual(engineState()["asleep"], "0", "a touch wakes the camera")
        assertLive("wake")
    }

}
