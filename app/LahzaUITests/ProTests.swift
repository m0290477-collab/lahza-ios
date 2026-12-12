import XCTest

/// Launch build: Lahza Pro (one non-consumable). Six cameras free, the rest locked with a badge; tapping a locked
/// camera opens the unlock sheet (Unlock / Restore / Not now) and never switches to it; StoreKit config purchase.
final class ProTests: XCTestCase {
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    func testLockUnlockRestore() {
        let app = XCUIApplication()
        // build 66: Pro is switched off in the app (ProGate); --progate turns the gated app back on for this test
        app.launchArguments = ["--ui-testing", "--demo", "--reset", "--onboarded", "--locked", "--progate", "-scene", "styles",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let luxury = el(app, "styles.body.luxury")
        XCTAssertTrue(luxury.waitForExistence(timeout: 10), "Styles grid")
        XCTAssertTrue(el(app, "lock.luxury").exists, "luxury carries a lock")
        for free in ["coral", "sunny", "night", "funny", "love", "nostalgia"] {
            XCTAssertFalse(el(app, "lock.\(free)").exists, "\(free) is free")
        }
        let locks = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'lock.'")).count
        print("IAP_LOCKS \(locks)")
        shot(app, "pro_01_styles_locked")
        luxury.tap()
        let sheet = el(app, "pro.sheet")
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "unlock sheet opens on a locked camera")
        XCTAssertTrue(el(app, "pro.buy").exists, "Unlock button")
        XCTAssertTrue(el(app, "pro.restore").exists, "Restore Purchases")
        sleep(2)
        print("IAP_BUY_LABEL \(el(app, "pro.buy").label)")
        shot(app, "pro_02_sheet")
        el(app, "pro.restore").tap()
        sleep(4)
        // Restore runs AppStore.sync(), which asks the simulator's (signed-out) Apple Account to sign in: cancel it
        let springboardR = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            var hit = false
            for q in [springboardR, app] { let c = q.buttons["Cancel"]; if c.exists && c.isHittable { c.tap(); hit = true; sleep(1); break } }
            if !hit { break }
        }
        shot(app, "pro_03_restore")
        print("IAP_RESTORE_MSG \(el(app, "pro.message").exists ? el(app, "pro.message").label : "-")")
        el(app, "pro.close").tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: sheet); waitForExpectations(timeout: 5)
        XCTAssertNotEqual((el(app, "camera.theme").value as? String) ?? "", "luxury", "locked camera not applied")
        // a free camera applies at once
        el(app, "styles.body.sunny").tap()
        sleep(1)
        XCTAssertFalse(sheet.exists, "no sheet for a free camera")
        // buy (StoreKit configuration in the simulator)
        luxury.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        el(app, "pro.buy").tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var confirmed = false
        for _ in 0..<20 where !confirmed {
            for q in [app, springboard] {
                for name in ["Purchase", "Buy", "Confirm", "Subscribe"] { // never "OK": that is the Apple Account sign-in
                    let b = q.buttons[name]
                    if b.exists && b.isHittable { b.tap(); confirmed = true; break }
                }
                if confirmed { break }
            }
            if !confirmed { usleep(500_000) }
        }
        print("IAP_STOREKIT_UI \(confirmed)")
        if !confirmed {
            // what the purchase put on screen (diagnostics for the CI simulator)
            shot(app, "pro_03b_after_buy")
            let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            // split up: one long concatenation timed out the type-checker on a slower CI machine
            let appButtons: [String] = app.buttons.allElementsBoundByIndex.prefix(30).map { $0.label }
            let sbButtons: [String] = sb.buttons.allElementsBoundByIndex.prefix(20).map { $0.label }
            let sbAlerts: [String] = sb.alerts.allElementsBoundByIndex.map { $0.label }
            let appList: String = appButtons.joined(separator: "|")
            let sbList: String = sbButtons.joined(separator: "|")
            let alertList: String = sbAlerts.joined(separator: "|")
            print("IAP_SCREEN app=\(appList) sb=\(sbList) alerts=\(alertList)")
        }
        if confirmed {
            sleep(3)
            for name in ["OK", "Done"] { let b = app.alerts.buttons[name]; if b.exists { b.tap() } }
            let lockGone = NSPredicate(format: "exists == false")
            expectation(for: lockGone, evaluatedWith: el(app, "lock.luxury")); waitForExpectations(timeout: 15)
            print("IAP_UNLOCKED \(!el(app, "lock.luxury").exists)")
            shot(app, "pro_04_unlocked")
        }
    }
}
