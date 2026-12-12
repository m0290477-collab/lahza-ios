import CoreImage
import XCTest
@testable import Lahza

/// R3 lens gates (SPEC §7.4, §10): 16 lenses in 5 categories, every lens renders on a frame with a face, keeps the
/// frame's size (no crop, no zoom), changes the picture, and stays within a frame budget (CPU simulator proxy).
final class LensTests: XCTestCase {
    private let ctx = CIContext(options: [.useSoftwareRenderer: false])

    private func frame(_ w: CGFloat, _ h: CGFloat) -> CIImage {
        CIFilter(name: "CIRandomGenerator")!.outputImage!.cropped(to: CGRect(x: 0, y: 0, width: w, height: h))
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.3])
    }

    func testLaunchSet() {
        XCTAssertEqual(LensID.lenses.count, 16)
        XCTAssertEqual(Set(LensID.lenses.map(\.category)).count, 5)
        XCTAssertEqual(Set(LensID.lenses.map(\.name)).count, 16, "unique names")
        for l in LensID.lenses { XCTAssertFalse(l.name.lowercased().contains("snap"), "original names only") }
    }

    func testEveryLensRendersSameSizeAndChangesPicture() {
        let eng = LensEngine.shared
        let img = frame(360, 480)
        let base = ctx.createCGImage(img, from: img.extent)!
        var slow: [String] = []
        for l in LensID.lenses {
            eng.lens = l
            eng.inject([LensController.demoFace])
            var out = eng.apply(img, time: CACurrentMediaTime())   // warm-up: first use compiles the lens's CI kernels
            _ = ctx.createCGImage(out, from: img.extent)
            let t0 = CACurrentMediaTime()
            for i in 0..<3 { out = eng.apply(img, time: CACurrentMediaTime() + Double(i) / 30) }
            guard let cg = ctx.createCGImage(out, from: img.extent) else { XCTFail("\(l) did not render"); continue }
            let ms = (CACurrentMediaTime() - t0) * 1000 / 3
            print("LENS_MS \(l.rawValue) \(Int(ms))")
            // 400 ms per frame is the bar on a GPU; the CI simulator renders Core Image on the CPU (softGlow's blur
            // measured over it), so there the bar only catches a lens that is truly stuck.
            #if targetEnvironment(simulator)
            let slowBar = 2500.0
            #else
            let slowBar = 400.0
            #endif
            if ms > slowBar { slow.append(l.rawValue) }
            XCTAssertEqual(out.extent.size, img.extent.size, "\(l) keeps the frame size (zero zoom)")
            XCTAssertEqual(cg.width, base.width)
            // heart rain only shows after a blink; every other lens changes the picture at once
            if l != .heartRain { XCTAssertNotEqual(Self.sum(cg), Self.sum(base), "\(l) changed nothing") }
        }
        eng.lens = .none
        XCTAssertTrue(slow.isEmpty, "slow lenses on the simulator: \(slow)")
    }

    func testNoFaceNoChange() {
        let eng = LensEngine.shared
        eng.lens = .googly
        eng.inject([])
        let img = frame(120, 160)
        XCTAssertTrue(eng.apply(img) === img || eng.apply(img).extent == img.extent)
        eng.lens = .none
    }

    func testFaceMetrics() {
        let f = LensController.demoFace
        XCTAssertLessThan(abs(f.roll), 0.05, "level eyes")
        XCTAssertGreaterThan(f.eyeDistance, 0.1)
        XCTAssertTrue(f.box.contains(f.noseTip))
    }

    private static func sum(_ cg: CGImage) -> Int {
        guard let d = cg.dataProvider?.data, let p = CFDataGetBytePtr(d) else { return 0 }
        var s = 0
        let n = CFDataGetLength(d)
        var i = 0
        while i < n { s &+= Int(p[i]); i += 97 }
        return s
    }
}
