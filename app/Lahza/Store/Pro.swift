import StoreKit
import SwiftUI
import UIKit

/// Build 66 (owner 2026-12-12 02:29: "remove Pro for now so I can test everything"): the single switch for
/// Lahza Pro. OFF: all 29 cameras are open, no lock badges, no unlock sheet, StoreKit is never asked. The purchase
/// code below stays as it is; set `enabled` back to true to bring Pro back. (UI tests can still exercise the gated
/// app with --progate.)
enum ProGate {
    static let enabled: Bool = false || (LaunchArgs.uiTesting && LaunchArgs.has("--progate"))
}

/// Launch build: Lahza Pro, ONE non-consumable in-app purchase (com.irqus.lahza.pro) that unlocks every camera.
/// Six cameras are free. No subscriptions. StoreKit 2; the entitlement is cached so launch never waits for it.
final class Pro: ObservableObject {
    static let shared = Pro()
    static let productID = "com.irqus.lahza.pro"
    /// The free cameras: three classics and three moods (varied colours, all with their own film or the bundled one).
    static let free: Set<String> = ["coral", "sunny", "night", "funny", "love", "nostalgia"]
    /// Fallback price label (the real one comes from the App Store in the user's currency).
    static let fallbackPrice = "$3.99"

    @Published private(set) var unlocked: Bool
    @Published private(set) var product: Product?
    @Published private(set) var busy = false
    @Published var message: String?
    private let key = "pro.unlocked"
    private var updates: Task<Void, Never>?

    private init() {
        let d = UserDefaults.standard
        if LaunchArgs.uiTesting {
            // UI tests: unlocked unless a test asks for the locked app ("--locked"); "--pro" forces unlocked
            unlocked = !LaunchArgs.has("--locked") || LaunchArgs.has("--pro")
        } else {
            unlocked = d.bool(forKey: key)
        }
    }

    func isLocked(_ id: String) -> Bool { ProGate.enabled && !unlocked && !Self.free.contains(id) }
    var lockedCount: Int { CameraTheme.presets.filter { !Self.free.contains($0.id) }.count }
    var priceLabel: String { product?.displayPrice ?? Self.fallbackPrice }

    /// Call once at launch (off the critical path): product info, current entitlement, and the updates listener.
    func start() {
        guard ProGate.enabled else { return }
        guard updates == nil else { return }
        updates = Task.detached(priority: .background) { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result {
                    await t.finish()
                    await self?.refresh()
                }
            }
        }
        Task.detached(priority: .utility) { [weak self] in
            await self?.loadProduct()
            await self?.refresh()
        }
    }

    private func loadProduct() async {
        guard let p = try? await Product.products(for: [Self.productID]).first else { return }
        await MainActor.run { self.product = p }
    }

    /// Re-reads the entitlement from StoreKit (works offline from the cached receipt).
    func refresh() async {
        if LaunchArgs.uiTesting && (LaunchArgs.has("--pro") || !LaunchArgs.has("--locked")) { return }
        var owned = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == Self.productID, t.revocationDate == nil { owned = true }
        }
        let has = owned
        await MainActor.run { self.set(has) }
    }

    private func set(_ v: Bool) {
        guard v != unlocked else { return }
        withAnimation(.easeInOut(duration: 0.3)) { unlocked = v }
        if !LaunchArgs.uiTesting { UserDefaults.standard.set(v, forKey: key) }
    }

    @MainActor
    func purchase() async -> Bool {
        guard !busy else { return false }
        busy = true; message = nil
        defer { busy = false }
        if product == nil { await loadProduct() }
        guard let p = product else {
            message = "The App Store is not reachable right now. Please try again in a moment."
            return false
        }
        do {
            switch try await p.purchase() {
            case .success(let v):
                if case .verified(let t) = v {
                    await t.finish()
                    set(true)
                    return true
                }
                message = "The purchase could not be verified."
            case .pending:
                message = "Your purchase is waiting for approval."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = "The purchase did not go through. Please try again."
        }
        return false
    }

    @MainActor
    func restore() async {
        guard !busy else { return }
        busy = true; message = nil
        defer { busy = false }
        do { try await AppStore.sync() } catch { }
        await refresh()
        if !unlocked { message = "No previous purchase of Lahza Pro was found for this Apple Account." }
    }

    @MainActor
    func grantForTesting() { if LaunchArgs.uiTesting { set(true) } }
}

// MARK: - unlock sheet

/// Presents the unlock sheet in its own window above everything (intro, Customize, Settings, album).
final class UnlockPresenter {
    static let shared = UnlockPresenter()
    private var window: UIWindow?
    /// Called with true after a purchase or restore unlocked Pro.
    private var onDone: ((Bool) -> Void)?

    func show(camera id: String?, done: ((Bool) -> Void)? = nil, attempt: Int = 0) {
        // build 66: Pro is off, so nothing is ever locked and there is no sheet to show
        guard ProGate.enabled else { done?(true); return }
        guard window == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) else {
            // launched by Siri / a control: the window scene is not active yet, try again shortly
            if attempt < 15 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.show(camera: id, done: done, attempt: attempt + 1) }
            } else if let s = scenes.first { present(in: s, camera: id, done: done) }
            return
        }
        present(in: scene, camera: id, done: done)
    }

    private func present(in scene: UIWindowScene, camera id: String?, done: ((Bool) -> Void)?) {
        guard window == nil else { return }
        onDone = done
        let w = UIWindow(windowScene: scene)
        w.windowLevel = .alert + 1
        w.backgroundColor = .clear
        let host = UIHostingController(rootView: UnlockSheet(camera: id) { [weak self] ok in self?.close(ok) })
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.makeKeyAndVisible()
        window = w
        Feedback.shared.play(.drawerOpen)
    }

    private func close(_ ok: Bool) {
        let cb = onDone
        onDone = nil
        window?.isHidden = true
        window = nil
        cb?(ok)
    }
}

struct UnlockSheet: View {
    let camera: String?
    let close: (Bool) -> Void
    @ObservedObject private var pro = Pro.shared
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var showcase: [CameraTheme] {
        let locked = CameraTheme.presets.filter { !Pro.free.contains($0.id) }
        // the camera that was tapped first, then a varied handful
        let first = locked.first(where: { $0.id == camera })
        let rest = ["luxury", "royal", "christmas", "ramadan", "wedding", "rage", "chill"].compactMap { id in locked.first(where: { $0.id == id }) }
        var seen = Set<String>()
        return ([first].compactMap { $0 } + rest).filter { seen.insert($0.id).inserted }.prefix(5).map { $0 }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(shown ? 0.55 : 0).ignoresSafeArea()
                .onTapGesture { dismiss(false) }
                .accessibilityHidden(true)
            card
                .offset(y: shown ? 0 : 700)
        }
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.86)) { shown = true }
        }
        .onChange(of: pro.unlocked) { _, v in
            if v {
                Feedback.shared.play(.chime)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { dismiss(true) }
            }
        }
    }

    private var card: some View {
        VStack(spacing: 18) {
            Capsule().fill(Color.white.opacity(0.25)).frame(width: 38, height: 5).padding(.top, 8)
                .accessibilityHidden(true)
            HStack(alignment: .bottom, spacing: -14) {
                ForEach(Array(showcase.enumerated()), id: \.element.id) { i, t in
                    if let img = RealSkin.thumb(t) {
                        Image(uiImage: img).resizable().interpolation(.high).scaledToFit()
                            .frame(height: i == 2 ? 120 : (i == 1 || i == 3 ? 104 : 88))
                            .rotationEffect(.degrees(Double(i - 2) * 6))
                            .shadow(color: .black.opacity(0.5), radius: 8, y: 6)
                            .zIndex(i == 2 ? 2 : (i == 1 || i == 3 ? 1 : 0))
                    }
                }
            }
            .frame(height: 128)
            .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(verbatim: "Lahza Pro")
                    .font(.system(.title, design: .default).weight(.semibold))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: "Every camera. One price. Yours to keep.")
                    .font(.system(.body))
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 10) {
                benefit("camera.aperture", "All \(pro.lockedCount) more cameras: moods, occasions and luxury bodies")
                benefit("film", "Their own assembly films and sample prints")
                benefit("sparkles", "Every camera we add later, included")
                benefit("checkmark.seal", "One-time purchase. No subscription.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            if let m = pro.message {
                Text(verbatim: m).font(.footnote).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
                    .accessibilityIdentifier("pro.message")
            }
            Button {
                Feedback.shared.play(.snap)
                Task { _ = await pro.purchase() }
            } label: {
                ZStack {
                    if pro.busy { ProgressView().tint(.black) } else {
                        Text(verbatim: pro.unlocked ? "Unlocked" : "Unlock for \(pro.priceLabel)")
                            .font(.system(.headline)).foregroundStyle(.black)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Capsule().fill(Color.white))
            }
            .buttonStyle(PressStyle(depth: 2))
            .disabled(pro.busy || pro.unlocked)
            .accessibilityIdentifier("pro.buy")
            .accessibilityLabel(Text(verbatim: "Unlock Lahza Pro for \(pro.priceLabel)"))
            HStack {
                Button {
                    Feedback.shared.play(.toggle)
                    Task { await pro.restore() }
                } label: {
                    Text(verbatim: "Restore Purchases").font(.system(.subheadline).weight(.medium))
                }
                .accessibilityIdentifier("pro.restore")
                Spacer()
                Button { dismiss(false) } label: {
                    Text(verbatim: "Not now").font(.system(.subheadline).weight(.medium))
                }
                .accessibilityIdentifier("pro.close")
            }
            .foregroundStyle(.white.opacity(0.75))
            .disabled(pro.busy)
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 26)
        .frame(maxWidth: 520)
        .background(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(Color(white: 0.09))
                .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
                .ignoresSafeArea(edges: .bottom)
        )
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pro.sheet")
        .accessibilityAddTraits(.isModal)
    }

    private func benefit(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon).font(.system(.body).weight(.semibold)).foregroundStyle(.white.opacity(0.9)).frame(width: 24)
                .accessibilityHidden(true)
            Text(verbatim: text).font(.system(.subheadline)).foregroundStyle(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func dismiss(_ ok: Bool) {
        withAnimation(reduceMotion ? .easeIn(duration: 0.15) : .easeIn(duration: 0.22)) { shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) { close(ok) }
    }
}

/// The small lock on a locked camera's card.
struct ProLockBadge: View {
    let id: String
    var size: CGFloat = 20
    @ObservedObject private var pro = Pro.shared
    var body: some View {
        if ProGate.enabled && pro.isLocked(id) {
            Image(systemName: "lock.fill")
                .font(.system(size: size * 0.5, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Circle().fill(Color.black.opacity(0.62)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.75))
                .accessibilityElement()
                .accessibilityIdentifier("lock.\(id)")
                .accessibilityLabel(Text(verbatim: "Locked, part of Lahza Pro"))
                .transition(.scale.combined(with: .opacity))
        }
    }
}
