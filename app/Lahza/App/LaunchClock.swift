import Combine
import Darwin
import SwiftUI

/// Launch build: how long from the process starting to (a) the camera screen with its shutter on screen and
/// (b) the first live frame on the glass. UI tests read it from the "qa.launch" probe; nothing is sent anywhere.
final class LaunchClock: ObservableObject {
    static let shared = LaunchClock()
    @Published private(set) var screenMs: Int = -1
    @Published private(set) var frameMs: Int = -1
    private var bag = Set<AnyCancellable>()

    /// Fallback origin when the kernel start time cannot be read: the first moment Swift code ran.
    static let swiftStart = Date()

    /// Milliseconds since this process was created (kernel start time, so it includes dyld and main()).
    static func sinceProcessStart() -> Int {
        let k = kernelMs()
        return k > 0 && k < 120_000 ? k : Int(Date().timeIntervalSince(swiftStart) * 1000)
    }

    private static func kernelMs() -> Int {
        var kinfo = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, u_int(mib.count), &kinfo, &size, nil, 0) == 0 else { return -1 }
        let st = kinfo.kp_proc.p_un.__p_starttime
        let start = Double(st.tv_sec) + Double(st.tv_usec) / 1_000_000
        return Int((Date().timeIntervalSince1970 - start) * 1000)
    }

    func screenShown() {
        guard screenMs < 0 else { return }
        screenMs = Self.sinceProcessStart()
    }

    func watch(_ engine: CameraEngine) {
        guard frameMs < 0, bag.isEmpty else { return }
        engine.$hasFrame.filter { $0 }.first().receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self, self.frameMs < 0 else { return }
            self.frameMs = Self.sinceProcessStart()
        }.store(in: &bag)
    }
}

struct LaunchProbeView: View {
    @ObservedObject var clock = LaunchClock.shared
    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityIdentifier("qa.launch")
            // the numbers in the label too: a plain element's value can come through empty to UI tests
            .accessibilityLabel("launch screen=\(String(clock.screenMs)) frame=\(String(clock.frameMs))")
            .accessibilityValue("screen=\(String(clock.screenMs)) frame=\(String(clock.frameMs))")
            .allowsHitTesting(false)
    }
}
