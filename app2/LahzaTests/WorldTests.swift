import XCTest
import SwiftUI
@testable import Lahza

/// R1 gate: the 29 worlds decode completely, every asset they name exists, the layout geometry is sound on every
/// size, text reads at 4.5:1, and build-65 album data still opens.
final class ThemeWorldDecodeTests: XCTestCase {
    private var raw: [[String: Any]] {
        let u = Bundle.main.url(forResource: "worlds", withExtension: "json")!
        let j = try! JSONSerialization.jsonObject(with: Data(contentsOf: u)) as! [String: Any]
        return j["themes"] as! [[String: Any]]
    }

    func testAll29Decode() {
        XCTAssertEqual(WorldCatalog.all.count, 29)
        XCTAssertEqual(Set(WorldCatalog.all.map(\.id)).count, 29)
        for id in ["coral", "sunny", "night", "funny", "love", "nostalgia", "luxury", "royal", "rage", "horror", "party", "chill",
                   "mystery", "sad", "energy", "mint", "lilac", "allcream", "berry", "christmas", "halloween", "ramadan", "birthday",
                   "eid", "wedding", "newyear", "kids", "graduation", "engagement"] {
            XCTAssertNotNil(WorldCatalog.world(id), id)
        }
    }

    /// Every enum case the JSON uses is one Swift knows (no silent fallback).
    func testNoUnknownCases() {
        func check<E: RawRepresentable>(_ t: E.Type, _ v: Any?, _ ctx: String) where E.RawValue == String {
            guard let s = v as? String else { return XCTFail("missing \(ctx)") }
            XCTAssertNotNil(E(rawValue: s), "\(ctx): unknown case \(s)")
        }
        for t in raw {
            let id = t["id"] as! String
            XCTAssertNotNil(ThemeWorld.Variant(rawValue: t["variant"] as! String), "\(id) variant")
            let r = t["r1"] as! [String: Any]
            check(ShutterKind.self, r["shutter"], "\(id).shutter")
            check(Glyph.self, r["glyph"], "\(id).glyph")
            check(LookKind.self, r["look"], "\(id).look")
            check(SwitchKind.self, r["switch"], "\(id).switch")
            check(CounterKind.self, r["counter"], "\(id).counter")
            check(TimerKind.self, r["timer"], "\(id).timer")
            check(AlbumKind.self, r["album"], "\(id).album")
            check(NameplateKind.self, r["nameplate"], "\(id).nameplate")
            check(ProKind.self, r["pro"], "\(id).pro")
            check(Ornament.self, r["ornament"], "\(id).ornament")
            check(DevelopStyle.self, r["develop"], "\(id).develop")
            check(AlbumLayout.self, r["albumLayout"], "\(id).albumLayout")
            check(Attach.self, r["attach"], "\(id).attach")
            check(DateForm.self, r["dateForm"], "\(id).dateForm")
            check(SettingsList.self, r["settingsList"], "\(id).settingsList")
            check(Signature.self, r["signature"], "\(id).signature")
            check(ChooserStage.self, r["chooserStage"], "\(id).chooserStage")
            check(BezelShape.self, (r["bezel"] as? [String: Any])?["shape"], "\(id).bezel")
        }
    }

    func testEveryTextureFontAndSoundExists() {
        let feels = ["shutter_down", "shutter_clack", "knob_click", "switch_slide", "print_slide", "drawer_open", "camera_flip", "album_open"]
        for w in WorldCatalog.all {
            for (slot, name) in w.textures { XCTAssertNotNil(Bundle.main.url(forResource: name, withExtension: "jpg"), "\(w.id) texture \(slot)") }
            for f in [w.fontFiles.display, w.fontFiles.label] where f != "system" {
                XCTAssertNotNil(Bundle.main.url(forResource: f, withExtension: "ttf"), "\(w.id) font \(f)")
                XCTAssertNotNil(WorldFonts.name(f), "\(w.id) font registers \(f)")
            }
            for s in feels { XCTAssertNotNil(Bundle.main.url(forResource: "\(w.soundPack)__\(s)", withExtension: "m4a"), "\(w.id) sound \(s)") }
            XCTAssertNotNil(Bundle.main.url(forResource: "intro_\(w.id)", withExtension: "json"), "\(w.id) film haptics")
        }
        XCTAssertNotNil(WorldFonts.name("Kalam-Bold"), "handwritten date font")
    }

    func testEveryVariantUsed() {
        XCTAssertEqual(Set(WorldCatalog.all.map(\.variant)), Set(ThemeWorld.Variant.allCases))
    }
}

final class VariantLayoutTests: XCTestCase {
    let sizes: [(String, CGSize)] = [("SE", CGSize(width: 375, height: 667)), ("Pro", CGSize(width: 402, height: 874)), ("ProMax", CGSize(width: 440, height: 956))]

    func testWindowIdenticalAndThreeByFour() {
        let w = VariantGeometry.window
        XCTAssertEqual(w.height / w.width, 4.0 / 3.0, accuracy: 0.001, "the window is exactly 3:4 (full-field 4:3, no crop)")
        for v in ThemeWorld.Variant.allCases {
            for (_, r) in VariantGeometry.places(v) { XCTAssertFalse(r.intersects(w.insetBy(dx: 1, dy: 1)), "\(v): a control sits on the viewfinder") }
        }
    }

    func testNoOverlapAndTargets() {
        for v in ThemeWorld.Variant.allCases {
            let p = VariantGeometry.places(v)
            let touch = p.filter { $0.key.touchable }
            for c in [Control.capture, .camera, .shots, .timer, .album, .look, .shutter, .pro, .flash, .settings] {
                XCTAssertNotNil(p[c], "\(v) has \(c)")
            }
            let keys = Array(touch.keys)
            for i in 0..<keys.count {
                for j in (i + 1)..<keys.count {
                    let a = VariantGeometry.target(touch[keys[i]]!), b = VariantGeometry.target(touch[keys[j]]!)
                    XCTAssertFalse(a.insetBy(dx: 0.5, dy: 0.5).intersects(b.insetBy(dx: 0.5, dy: 0.5)), "\(v): \(keys[i]) and \(keys[j]) touch areas overlap")
                }
            }
            for (name, size) in sizes {
                let k = VariantGeometry.fit(size).k
                for (c, r) in touch {
                    let t = VariantGeometry.target(r)
                    let minPt = name == "SE" ? 40.0 : 44.0
                    XCTAssertGreaterThanOrEqual(min(t.width, t.height) * k, minPt - 0.01, "\(v) \(name): \(c) target \(min(t.width, t.height) * k) pt")
                    XCTAssertGreaterThanOrEqual(t.minX, -0.01, "\(v) \(c) left edge"); XCTAssertLessThanOrEqual(t.maxX, VariantGeometry.canvas.width + 0.01, "\(v) \(c) right edge")
                }
            }
        }
    }

    func testDevelopStylesKeepWholePrint() {
        for s in DevelopStyle.allCases {
            XCTAssertGreaterThanOrEqual(s.duration, 2.8, "\(s)")
            XCTAssertLessThanOrEqual(s.duration, 3.6, "\(s)")
        }
        // the presented print fits inside the safe area on the smallest screen
        let h = PrintCard.height(for: 200)
        let fitK = min(1.25, (667 - 20 - 12 - 8 - 12) / h, (375 - 32) / 200)
        XCTAssertLessThanOrEqual(h * fitK, 667 - 52)
    }
}

final class ContrastTests: XCTestCase {
    func testTextReadsOnEveryWorld() {
        for w in WorldCatalog.all {
            let panel = w.materials["panel"]?.rgb ?? RGB(hex: w.palette.cream)
            let ink = W.readable(on: panel, prefer: RGB(hex: w.palette.ink))
            XCTAssertGreaterThanOrEqual(ink.contrast(panel), 4.5, "\(w.id): ink on panel")
            let accent = RGB(hex: w.palette.accent)
            let onAccent = W.readable(on: accent, prefer: RGB(hex: w.palette.cream))
            XCTAssertGreaterThanOrEqual(onAccent.contrast(accent), 4.5, "\(w.id): text on accent")
            let bg = RGB(hex: w.palette.bgTop).mixed(RGB(hex: w.palette.bgBottom), 0.5)
            XCTAssertGreaterThanOrEqual(W.readable(on: bg, prefer: RGB(hex: w.palette.ink)).contrast(bg), 4.5, "\(w.id): text on backdrop")
        }
    }
}

final class MigrationTests: XCTestCase {
    /// A build-65 album index (every optional field in use) still opens with all prints and their extras.
    func testBuild65RollIndexOpens() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mig-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let id1 = UUID(), id2 = UUID()
        let json = """
        [{"id":"\(id1.uuidString)","isVideo":false,"file":"a.jpg","thumb":"a_t.jpg","date":700000000,"lookID":"natural","favorite":true,
          "framed":true,"frameSpec":{"paper":{"r":1,"g":1,"b":1},"paper2":{"r":0.9,"g":0.9,"b":0.9},"accent":{"r":0.5,"g":0.5,"b":0.5},"mark":{"r":0.2,"g":0.2,"b":0.2},"pattern":"band"},
          "sound":"a.m4a","unlockAt":800000000},
         {"id":"\(id2.uuidString)","isVideo":true,"file":"b.mov","thumb":"b_t.jpg","date":700000100,"lookID":"veil","favorite":false,"strip":false}]
        """
        for f in ["a.jpg", "a_t.jpg", "b.mov", "b_t.jpg", "a.m4a"] { FileManager.default.createFile(atPath: dir.appendingPathComponent(f).path, contents: Data([1, 2, 3])) }
        let idx = dir.appendingPathComponent("roll.json")
        try json.data(using: .utf8)!.write(to: idx)
        let items = RollStore.loadIndex(idx, dir: dir)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items.first(where: { $0.id == id1 })?.favorite, true)
        XCTAssertNotNil(items.first(where: { $0.id == id1 })?.unlockAt, "time capsule kept")
        XCTAssertEqual(items.first(where: { $0.id == id1 })?.sound, "a.m4a", "sound print kept")
        XCTAssertEqual(items.first(where: { $0.id == id1 })?.frameSpec?.pattern, "band")
    }

    func testOldCameraChoiceCarriesOver() {
        XCTAssertNotNil(WorldCatalog.world("allcream"), "old colourway ids are world ids")
    }
}
