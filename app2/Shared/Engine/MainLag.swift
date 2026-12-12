import Combine
import Foundation
import QuartzCore

/// UI tests only (build 55): measures how long the main thread takes to answer, from inside the app, so a slow
/// XCUITest tap (which also waits for animations to settle) can be told apart from real main-thread blocking.
/// A background queue pings the main queue every 16 ms; each ping's delay is how long the main thread was busy.
/// `mark(_:)` tags a user action (a mode toggle, a Customize pick); for each one the worst single stall and the
/// total busy time in the 1 s after it are kept. The qa.engine probe shows the summary.
final class MainLag {
    static let shared = MainLag()
    private let q = DispatchQueue(label: "lahza.mainlag", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var inFlight = false
    private var samples: [(t: CFTimeInterval, d: Double)] = []
    private var pending: [(name: String, at: CFTimeInterval)] = []
    private var results: [String: [(stall: Double, busy: Double)]] = [:]
    private var cached = "lag3=0"
    private var lastPublish: CFTimeInterval = 0

    func start() {
        guard LaunchArgs.uiTesting else { return }
        // build 63: started by the first mark as well (Settings can open before the camera's watchdog runs)
        q.async {
            guard self.timer == nil else { return }
            let t = DispatchSource.makeTimerSource(queue: self.q)
            t.schedule(deadline: .now(), repeating: .milliseconds(16), leeway: .milliseconds(2))
            t.setEventHandler { [weak self] in self?.ping() }
            t.resume()
            self.timer = t
        }
    }

    /// A user action happened now (call on main).
    func mark(_ name: String) {
        guard LaunchArgs.uiTesting else { return }
        start()
        let now = CACurrentMediaTime()
        q.async { self.pending.append((name, now)) }
    }

    /// "lag3=<worst stall ms in the last 3 s> <name>=<count>/<median stall>/<max stall>/<median busy> ..."
    func summary() -> String { q.sync { cached } }

    private func ping() {
        guard !inFlight else { return }
        inFlight = true
        let t0 = CACurrentMediaTime()
        DispatchQueue.main.async {
            let d = CACurrentMediaTime() - t0
            self.q.async {
                self.inFlight = false
                self.samples.append((t0, d))
                self.resolve(now: t0 + d)
            }
        }
    }

    private func resolve(now: CFTimeInterval) {
        samples.removeAll { now - $0.t > 10 }
        while let p = pending.first, now - p.at > 1.2 {
            pending.removeFirst()
            let w = samples.filter { $0.t >= p.at - 0.02 && $0.t <= p.at + 1.0 }
            let stall = (w.map(\.d).max() ?? 0) * 1000
            let busy = w.reduce(0) { $0 + $1.d } * 1000
            results[p.name, default: []].append((stall, busy))
        }
        let lag3 = Int((samples.filter { now - $0.t <= 3 }.map(\.d).max() ?? 0) * 1000)
        var parts = ["lag3=\(lag3)"]
        for name in results.keys.sorted() {
            let r = results[name]!
            let st = r.map(\.stall).sorted(), bu = r.map(\.busy).sorted()
            parts.append("\(name)=\(r.count)/\(Int(st[st.count / 2]))/\(Int(st.last!))/\(Int(bu[bu.count / 2]))")
        }
        cached = parts.joined(separator: " ")
        // build 63: also published on its own probe (qa.lag), which keeps updating while the camera is paused
        // under Settings or the album (qa.engine only updates while the camera runs)
        if now - lastPublish > 0.25 {
            lastPublish = now
            let c = cached
            DispatchQueue.main.async { LagProbe.shared.text = c }
        }
    }
}


/// UI tests only (build 63): the MainLag summary as its own accessibility probe (qa.lag).
final class LagProbe: ObservableObject {
    static let shared = LagProbe()
    @Published var text = "lag3=0"
}
