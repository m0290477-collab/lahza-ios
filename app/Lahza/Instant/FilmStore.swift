import Foundation
import SwiftUI

/// Launch build: the camera intro films are On-Demand Resources (tag film_<camera id>). The first-launch film is
/// in the app bundle; every other film downloads the first time it is needed (or quietly in the background once
/// its camera is picked) and then stays on the phone, so replays work offline.
final class FilmStore: ObservableObject {
    static let shared = FilmStore()

    /// Every camera with a film, downloaded or not (films.json is written at build time).
    let catalog: [String]
    /// Films inside the app bundle (no download ever).
    let bundled: Set<String>
    /// 0…1 while a film downloads.
    @Published private(set) var progress: [String: Double] = [:]
    private var requests: [String: NSBundleResourceRequest] = [:]
    private var ready: Set<String> = []
    private var waiting: [String: [(Bool) -> Void]] = [:]
    private var watchers: [String: NSKeyValueObservation] = [:]

    init() {
        struct Index: Decodable { let films: [String]; let bundled: [String] }
        if let u = Bundle.main.url(forResource: "films", withExtension: "json"),
           let d = try? Data(contentsOf: u), let ix = try? JSONDecoder().decode(Index.self, from: d) {
            catalog = ix.films
            bundled = Set(ix.bundled)
        } else {
            // no index (old project file): whatever is in the bundle
            let ids = CameraTheme.presets.map(\.id) + ["funny", "luxury", "rage", "love"]
            let present = ids.filter { Bundle.main.url(forResource: "intro_\($0)", withExtension: "mp4") != nil }
            catalog = Array(Set(present)).sorted()
            bundled = Set(present)
        }
        ready = bundled
    }

    private static func tag(_ id: String) -> String { "film_\(id)" }

    /// The film's file when it is on the phone (bundled, or downloaded and being accessed).
    func url(_ id: String) -> URL? {
        guard ready.contains(id) || bundled.contains(id) else { return nil }
        return Bundle.main.url(forResource: "intro_\(id)", withExtension: "mp4")
    }

    func isReady(_ id: String) -> Bool { url(id) != nil }

    /// Makes the film available. `urgent` = the user is waiting for it (shown with progress); otherwise a quiet
    /// background download. Calls back on the main queue with whether the film can play now.
    func fetch(_ id: String, urgent: Bool, done: ((Bool) -> Void)? = nil) {
        guard catalog.contains(id) else { done?(false); return }
        if isReady(id) { done?(true); return }
        if let done { waiting[id, default: []].append(done) }
        if let r = requests[id] {
            if urgent { r.loadingPriority = NSBundleResourceRequestLoadingPriorityUrgent }
            return
        }
        let r = NSBundleResourceRequest(tags: [Self.tag(id)])
        r.loadingPriority = urgent ? NSBundleResourceRequestLoadingPriorityUrgent : 0.2
        requests[id] = r
        // keep downloaded films unless the phone is really short of space
        Bundle.main.setPreservationPriority(0.9, forTags: [Self.tag(id)])
        r.conditionallyBeginAccessingResources { [weak self] available in
            DispatchQueue.main.async {
                guard let self else { return }
                if available { self.finish(id, ok: true); return }
                self.watchers[id] = r.progress.observe(\.fractionCompleted, options: [.new]) { [weak self] p, _ in
                    let f = p.fractionCompleted
                    DispatchQueue.main.async { self?.progress[id] = f }
                }
                self.progress[id] = 0
                r.beginAccessingResources { [weak self] error in
                    DispatchQueue.main.async { self?.finish(id, ok: error == nil) }
                }
            }
        }
    }

    private func finish(_ id: String, ok: Bool) {
        watchers[id] = nil
        progress[id] = nil
        if ok {
            ready.insert(id)
            if LaunchArgs.uiTesting { print("ODR_READY \(id)") }
        } else {
            // offline or out of space: drop the request so the next try starts fresh
            requests[id] = nil
        }
        let cbs = waiting.removeValue(forKey: id) ?? []
        for cb in cbs { cb(ok && isReady(id)) }
    }

    /// Re-open films downloaded on an earlier launch (no network; resolves at once when they are still there).
    func restoreDownloaded(_ ids: [String]) {
        for id in ids where catalog.contains(id) && !bundled.contains(id) { fetch(id, urgent: false) }
    }
}
