import AVKit
import SwiftUI

/// One print, big, with favourite / share / delete. Swipe for the next one.
struct PrintViewer: View {
    let items: [RollItem]
    let start: RollItem
    let close: () -> Void
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var router: Router
    @EnvironmentObject var settings: AppSettings
    @State private var current: UUID?
    @State private var confirmDelete = false
    @State private var decorating = false
    @State private var writing = false
    @State private var flipping = false
    @State private var sealing = false
    @State private var carding = false

    var body: some View {
        ZStack {
            W.backdrop.ignoresSafeArea()
            TabView(selection: $current) {
                ForEach(items) { item in
                    DetailPage(item: item).tag(Optional(item.id))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            VStack {
                HStack {
                    Button(action: close) { Image(systemName: "xmark") }
                        .buttonStyle(WorldButtonStyle(size: 46, tone: .body, feel: nil))
                        .accessibilityIdentifier("roll.detail.close")
                        .accessibilityLabel(L("a11y.close"))
                    Spacer()
                    if let it = currentItem {
                        Text(verbatim: LookLibrary.shared.look(at: LookLibrary.shared.index(of: it.lookID)).name)
                            .font(W.font(13, .heavy)).foregroundStyle(W.ink)
                            .padding(.horizontal, 12).frame(height: 30)
                            .background(Capsule().fill(W.panelLight))
                            .shadow(color: W.shadow.opacity(0.2), radius: 2, y: 2)
                    }
                }
                if let it = currentItem, !it.isVideo, !TimeCapsule.sealed(it), it.strip != true {
                    // what save / share hands out: the whole print (default) or the photo only
                    FrameChoice(withFrame: $settings.printFrame, compact: true)
                        .padding(.top, 4)
                }
                Spacer()
                // build 14: the bar only shows with a print to act on (it showed as a blank cream pill when the
                // viewer lost its print after a decorate)
                if currentItem != nil {
                    DetailActions(item: currentItem, confirmDelete: $confirmDelete, decorate: $decorating, write: $writing, flipbook: $flipping, seal: $sealing, card: $carding)
                }
            }
            .padding(16)
        }
        .onChange(of: roll.items.map(\.id)) { _, ids in
            // the print on screen went away (deleted elsewhere): show the next one, or close when none is left
            if let c = current, !ids.contains(c) {
                if let f = currentItem { current = f.id } else { close() }
            }
        }
        .onAppear {
            current = start.id
            if router.albumRoute == "decorate" {
                router.albumRoute = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { decorating = true }
            }
            if router.albumRoute == "write" {
                router.albumRoute = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { writing = true }
            }
        }
        .fullScreenCover(isPresented: $decorating) {
            if let it = currentItem {
                DecorateView(item: it) { decorating = false }
                    .qaProbe()
                    .environmentObject(roll)
                    .environmentObject(settings)
                    .statusBarHidden(true)
            }
        }
        .fullScreenCover(isPresented: $carding) {
            if let it = currentItem {
                ShareCardSheet(item: it) { carding = false }
                    .environmentObject(roll)
                    .environmentObject(WorldStore.shared)
            }
        }
        .sheet(isPresented: $sealing) {
            if let it = currentItem {
                CapsuleSheet(item: it) { sealing = false }
                    .environmentObject(roll)
                    .presentationDetents([.large])
                    .presentationBackground(W.panel)
            }
        }
        .onDisappear { SoundPrints.shared.stopPlayback() }
        .onChange(of: current) { _, _ in SoundPrints.shared.stopPlayback() }
        .fullScreenCover(isPresented: $writing) {
            if let it = currentItem {
                InkEditor(item: it) { writing = false }
                    .environmentObject(roll)
                    .statusBarHidden(true)
            }
        }
        .fullScreenCover(isPresented: $flipping) {
            if let it = currentItem {
                FlipbookView(item: it) { flipping = false }
                    .qaProbe()
                    .environmentObject(roll)
                    .statusBarHidden(true)
            }
        }
        .confirmationDialog(L("roll.delete.confirm"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(L("roll.delete"), role: .destructive) { deleteCurrent() }
                .accessibilityIdentifier("roll.delete.confirm")
        } message: {
            Text(verbatim: L("roll.delete.note"))
        }
    }

    private var currentItem: RollItem? {
        roll.items.first(where: { $0.id == current }) ?? roll.items.first(where: { $0.id == start.id })
            ?? items.lazy.compactMap { i in roll.items.first(where: { $0.id == i.id }) }.first ?? roll.items.first
    }

    private func deleteCurrent() {
        guard let it = currentItem else { return }
        Feedback.shared.play(.drawerClose)
        let list = roll.items
        let idx = list.firstIndex(where: { $0.id == it.id }) ?? 0
        roll.delete(it.id)
        let rest = roll.items
        if rest.isEmpty { close(); return }
        current = rest[min(idx, rest.count - 1)].id
    }
}

struct DetailPage: View {
    let item: RollItem
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        GeometryReader { g in
            Group {
                if item.isVideo {
                    // the live record: an edited clip has a new file under the same id (build 41)
                    let live = roll.items.first(where: { $0.id == item.id }) ?? item
                    // build 54 (owner): a clip is a print, the same shape and size as a photo print
                    let topBand: CGFloat = 118, bottomBand: CGFloat = 112
                    let w = min(g.size.width - 48, (g.size.height - topBand - bottomBand) / 1.3)
                    DetailVideoPrint(item: live, width: w, showFrame: settings.printFrame)
                        .id(live.file)
                        .rotationEffect(.degrees(settings.printFrame ? -1.5 : 0))
                        .shadow(color: W.shadow.opacity(0.3), radius: 14, y: 10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.top, topBand)
                        .padding(.bottom, bottomBand)
                } else {
                    // the live record (a decorated print has new files under the same id)
                    DetailPhoto(item: roll.items.first(where: { $0.id == item.id }) ?? item, size: g.size)
                }
            }
        }
    }
}

/// One photo print in the viewer. Health audit: its picture is decoded off the main thread at screen size and cached
/// (it was a full-size decode on the main thread on every re-draw of the page); the thumbnail shows meanwhile.
struct DetailPhoto: View {
    let item: RollItem
    let size: CGSize
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var settings: AppSettings
    @ObservedObject private var sound = SoundPrints.shared
    @State private var photo: UIImage?
    @State private var photoKey = ""

    private var sealed: Bool { TimeCapsule.sealed(item) }
    private var asPrint: Bool { settings.printFrame || sealed || item.strip == true }
    private var bareCut: Bool { !asPrint && item.framed == true && item.noFrame != true }
    private var key: String { item.file + (bareCut ? "|bare" : "") }

    var body: some View {
        // centred between the top controls (close + frame choice) and the action bar (build 14)
        let topBand: CGFloat = 118, bottomBand: CGFloat = 112
        let w: CGFloat = min(size.width - 48, (size.height - topBand - bottomBand) / 1.3)
        let shown: UIImage? = photoKey == key ? photo : nil
        Group {
            if asPrint {
                RollPrint(item: item, image: sealed ? nil : (shown ?? roll.thumbnail(item)), width: w)
                    .overlay(alignment: .bottomTrailing) { soundButton(w: w) }
                    .onTapGesture {
                        // photo fun: tapping a sound print plays its sound
                        if let u = roll.soundURL(item), !sealed { SoundPrints.shared.play(u, id: item.id) }
                    }
                    .rotationEffect(.degrees(-1.5))
                    .shadow(color: W.shadow.opacity(0.3), radius: 14, y: 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.top, topBand)
                    .padding(.bottom, bottomBand)
            } else if let bare = shown ?? bareThumb {
                // build 27 (owner): "Photo only" shows the bare photo, exactly what save / share hand out
                Image(uiImage: bare).resizable().scaledToFit()
                    .frame(maxWidth: size.width - 32, maxHeight: size.height - topBand - bottomBand)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .shadow(color: W.shadow.opacity(0.3), radius: 14, y: 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.top, topBand)
                    .padding(.bottom, bottomBand)
                    .overlay(alignment: .bottomTrailing) { soundButton(w: w) }
                    .accessibilityIdentifier("roll.detail.photoOnly")
            }
        }
        .task(id: key) { await load() }
    }

    private var bareThumb: UIImage? {
        guard let t = roll.thumbnail(item) else { return nil }
        return bareCut ? PrintExport.photoOnly(fromFramed: t) : t
    }

    private func load() async {
        guard !sealed else { return }
        let k = key
        let px = Int(max(size.width, size.height) * UIScreen.main.scale)
        let img = await PrintImages.load(roll.url(item), maxPixel: px, bare: bareCut)
        photo = img
        photoKey = k
    }

    /// Photo fun: a print with its sound plays it (tap again to stop).
    @ViewBuilder private func soundButton(w: CGFloat) -> some View {
        if let url = roll.soundURL(item), !sealed {
            Button { SoundPrints.shared.play(url, id: item.id) } label: { SoundChip(playing: sound.playingID == item.id, size: 1.6) }
                .buttonStyle(.plain)
                .padding(w * 0.03)
                .accessibilityIdentifier("print.sound")
                .accessibilityLabel(sound.playingID == item.id ? "Stop sound" : "Play sound")
        }
    }
}

struct DetailActions: View {
    let item: RollItem?
    @Binding var confirmDelete: Bool
    @Binding var decorate: Bool
    @Binding var write: Bool
    @Binding var flipbook: Bool
    @Binding var seal: Bool
    @Binding var card: Bool
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        HStack(spacing: 8) {
            if let it = item, TimeCapsule.sealed(it) {
                // photo fun: a sealed time capsule can only wait (or be removed)
                Label { Text(verbatim: "Sealed until \(TimeCapsule.dateText(it.unlockAt ?? Date()))") } icon: { Image(systemName: "hourglass") }
                    .font(W.font(14, .heavy)).foregroundStyle(W.ink)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityIdentifier("roll.sealedNote")
                Button { confirmDelete = true } label: { Image(systemName: "trash") }
                    .buttonStyle(WorldButtonStyle(size: 44, tone: .body, feel: .button))
                    .accessibilityIdentifier("roll.delete")
                    .accessibilityLabel(L("roll.delete"))
            } else if let it = item {
                Button { roll.toggleFavorite(it.id) } label: { Image(systemName: it.favorite ? "heart.fill" : "heart") }
                    .buttonStyle(WorldButtonStyle(size: 44, tone: .panel, lit: it.favorite, feel: .like))
                    .accessibilityIdentifier("roll.fav")
                    .accessibilityLabel(L("roll.favorites"))
                Group {
                    if it.isVideo {
                        ShareLink(item: roll.url(it)) { shareFace }
                    } else {
                        ShareLink(item: roll.shared(it, frame: settings.printFrame),
                                  preview: SharePreview(Text(verbatim: L("roll.share")), image: Image(uiImage: roll.thumbnail(it) ?? UIImage()))) { shareFace }
                    }
                }
                .simultaneousGesture(TapGesture().onEnded { Feedback.shared.play(.share) })
                .accessibilityIdentifier("roll.share")
                .accessibilityLabel(L("roll.share"))
                if !it.isVideo {
                    // R4: the print on the camera's own share card (1080 x 1350)
                    Button { card = true } label: { Image(systemName: "rectangle.portrait.on.rectangle.portrait.angled.fill") }
                        .buttonStyle(WorldButtonStyle(size: 44, tone: .panel, feel: .pop))
                        .accessibilityIdentifier("roll.shareCard")
                        .accessibilityLabel("Share card")
                }
                if !it.isVideo && it.strip != true {
                    // photo fun: write on the print's bottom border with a marker
                    Button { write = true } label: { Image(systemName: "pencil.tip") }
                        .buttonStyle(WorldButtonStyle(size: 44, tone: .panel, feel: .pop))
                        .accessibilityIdentifier("roll.write")
                        .accessibilityLabel("Write on the print")
                }
                if it.strip != true {
                    // decorate: the editor (photos, and videos since build 41)
                    Button { decorate = true } label: { Image(systemName: "face.smiling.inverse") }
                        .buttonStyle(WorldButtonStyle(size: 44, tone: .panel, feel: .pop))
                        .accessibilityIdentifier("roll.decorate")
                        .accessibilityLabel(L("roll.decorate"))
                }
                if it.isVideo {
                    // build 42: flip through the clip as a stack of prints
                    Button { flipbook = true } label: { Image(systemName: "book.pages.fill") }
                        .buttonStyle(WorldButtonStyle(size: 44, tone: .panel, feel: .pop))
                        .accessibilityIdentifier("roll.flipbook")
                        .accessibilityLabel("Flipbook")
                }
                if !it.isVideo {
                    // photo fun: time capsule (seal the print until a day you choose)
                    Button { seal = true } label: { Image(systemName: "hourglass") }
                        .buttonStyle(WorldButtonStyle(size: 44, tone: .panel, feel: .pop))
                        .accessibilityIdentifier("roll.capsule")
                        .accessibilityLabel("Time capsule")
                }
                Button { confirmDelete = true } label: { Image(systemName: "trash") }
                    .buttonStyle(WorldButtonStyle(size: 44, tone: .body, feel: .button))
                    .accessibilityIdentifier("roll.delete")
                    .accessibilityLabel(L("roll.delete"))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 70)
        .background(Capsule().fill(W.panelLight.opacity(0.9)).shadow(color: W.shadow.opacity(0.2), radius: 8, y: 4))
    }

    private var shareFace: some View {
        ZStack {
            Circle().fill(W.accent)
            Image(systemName: "square.and.arrow.up").font(.system(size: 20, weight: .bold)).foregroundStyle(W.onAccent)
        }
        .frame(width: 54, height: 54)
        .shadow(color: W.shadow.opacity(0.3), radius: 3, y: 3)
    }
}
