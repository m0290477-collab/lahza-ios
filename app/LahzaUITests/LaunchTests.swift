import XCTest

/// Launch build: later launches open straight on a ready camera (no film, no chooser) and fast.
final class LaunchTests: XCTestCase {
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func probe(_ app: XCUIApplication) -> (Int, Int) {
        let e = el(app, "qa.launch")
        var v = (e.value as? String) ?? ""
        if !v.contains("screen=") { v = e.label }
        print("LAUNCH_METRICS_RAW value=\((e.value as? String) ?? "nil") label=\(e.label)")
        var screen = -1, frame = -1
        for part in v.split(separator: " ") {
            let kv = part.split(separator: "=")
            guard kv.count == 2, let n = Int(kv[1].replacingOccurrences(of: ",", with: "")) else { continue } // "3,105" (grouped)
            if kv[0] == "screen" { screen = n } else if kv[0] == "frame" { frame = n }
        }
        return (screen, frame)
    }

    /// A returning launch: camera at once, no intro film, no chooser; logs time to shutter and first frame.
    func testLaunchStraightToCamera() {
        let app = XCUIApplication()
        // a real returning launch: "--intro-every" would have played a film before this build
        app.launchArguments = ["--ui-testing", "--demo", "--onboarded", "--intro-every", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        var samples: [(Int, Int)] = []
        var outside: [Int] = []
        for run in 0..<3 {
            let t0 = Date()
            app.launch()
            XCTAssertTrue(el(app, "btn.shutter").waitForExistence(timeout: 10), "shutter on a returning launch (run \(run))")
            outside.append(Int(Date().timeIntervalSince(t0) * 1000))
            XCTAssertFalse(el(app, "intro.view").exists, "no intro film on a later launch")
            XCTAssertFalse(el(app, "intro.confirm").exists, "no camera chooser on a later launch")
            let p = el(app, "qa.launch")
            XCTAssertTrue(p.waitForExistence(timeout: 5))
            let deadline = Date().addingTimeInterval(8)
            while probe(app).1 < 0 && Date() < deadline { usleep(200_000) }
            samples.append(probe(app))
            app.terminate()
        }
        let line = samples.map { "screen=\($0.0)ms frame=\($0.1)ms" }.joined(separator: " | ")
            + " | runner launch->shutter " + outside.map { "\($0)ms" }.joined(separator: ",")
        print("LAUNCH_METRICS " + line)
        let a = XCTAttachment(string: line); a.name = "launch_metrics"; a.lifetime = .keepAlways; add(a)
        // warm launches on the CI simulator (software rendering, shared runner): generous bound
        if let best = samples.map({ $0.0 }).filter({ $0 > 0 }).min() { XCTAssertLessThan(best, 4000, "camera screen shown") }
        // the shutter works right away
        app.launch()
        let shutter = el(app, "btn.shutter")
        XCTAssertTrue(shutter.waitForExistence(timeout: 10))
        let ts = Date()
        shutter.tap()
        XCTAssertTrue(el(app, "print.out").waitForExistence(timeout: 6), "first shot right after launch")
        print("PERF_METRICS shutter_to_print_ms=\(Int(Date().timeIntervalSince(ts) * 1000)) (includes XCUITest tap + query overhead)")
    }

    /// Launch build: a film that is not in the app bundle (On-Demand Resources) still plays (Debug embeds the packs).
    func testFilmOnDemand() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--demo", "--onboarded", "--intro-demo", "-intro-variant", "luxury",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let video = el(app, "intro.video")
        XCTAssertTrue(video.waitForExistence(timeout: 20), "on-demand film plays")
        XCTAssertEqual(video.value as? String, "luxury", "the requested camera's film, not a fallback")
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "odr_luxury"; a.lifetime = .keepAlways; add(a)
    }
}

/// Launch build: Siri & Shortcuts paths (the intent posts into IntentInbox; launch args stand in for Siri).
final class IntentTests: XCTestCase {
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testTakePhotoIntent() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--demo", "--reset", "--onboarded", "--intent-shoot", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(el(app, "print.out").waitForExistence(timeout: 12), "Take a photo with Lahza fires the shutter")
    }

    func testOpenCameraIntent() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--demo", "--reset", "--onboarded", "-intent-open", "sunny", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(el(app, "btn.shutter").waitForExistence(timeout: 10))
        sleep(2)
        XCTAssertEqual(el(app, "camera.theme").value as? String, "sunny", "Open Sunny in Lahza")
        app.terminate()
        // build 66: Pro is off (ProGate), so a former Pro camera opens straight away, with no unlock sheet
        app.launchArguments = ["--ui-testing", "--demo", "--reset", "--onboarded", "--locked", "-intent-open", "royal", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(el(app, "btn.shutter").waitForExistence(timeout: 10))
        sleep(2)
        XCTAssertFalse(el(app, "pro.sheet").exists, "no unlock sheet while Pro is off")
        XCTAssertEqual(el(app, "camera.theme").value as? String, "royal", "Open Royal in Lahza")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'lock.'")).firstMatch.exists, "no lock badges")
    }
}
