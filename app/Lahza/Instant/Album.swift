import AVKit
import SwiftUI

/// The album: prints pinned to a cream board, three across, each a little crooked. Tap one to open it.
struct AlbumView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var roll: RollStore
    @State private var favoritesOnly = false
    @State private var selected: RollItem?
    /// Photo fun: the memory wall (prints hung on a corkboard / fridge) instead of the grid.
    @AppStorage("album.wall") private var wall = false

    private var items: [RollItem] { favoritesOnly ? roll.items.filter { $0.favorite } : roll.items }

    var body: some View {
        ZStack {
            Clay.backdrop.ignoresSafeArea()
            VStack(spacing: 0) {
                AlbumHeader(favoritesOnly: $favoritesOnly, wall: $wall, items: items) {
                    model.feel.play(.pop)
                    model.showRoll = false
                }
                .padding(.horizontal, 22)
                .padding(.top, 10)
                if items.isEmpty {
                    AlbumEmpty()
                } else if wall {
                    MemoryWall(items: items) { it in
                        model.feel.play(.printSlide)
                        selected = it
                    }
                } else {
                    // health audit: video prints stop looping while a print is open on top of the board
                    PinBoard(items: items, live: selected == nil) { it in
                        model.feel.play(.printSlide)
                        selected = it
                    }
                }
            }
            // build 18: the board follows the selected camera (texture, light, depth)
            .background(AlbumBoardView())
            if let s = selected {
                PrintDetail(items: items, start: s) {
                    model.feel.play(.pop)
                    selected = nil
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.86), value: selected?.id)
        .environment(\.colorScheme, .dark)
        .onAppear {
            roll.warmThumbnails(items)
            // screenshot deep link: open the first print straight into the sticker editor
            if model.albumRoute == "decorate" || model.albumRoute == "write", let first = items.first { selected = first }
            // build 54 screenshots: open the first video / photo print in the viewer
            if model.albumRoute == "detail-video" { model.albumRoute = nil; selected = items.first(where: { $0.isVideo }) }
            if model.albumRoute == "detail-photo" { model.albumRoute = nil; selected = items.first(where: { !$0.isVideo }) }
        }
    }
}

struct AlbumHeader: View {
    @Binding var favoritesOnly: Bool
    @Binding var wall: Bool
    let items: [RollItem]
    let close: () -> Void
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        HStack(spacing: 8) {
            Button(action: close) { Image(systemName: isArabicUI ? "chevron.right" : "chevron.left") }
                .buttonStyle(ClayButtonStyle(size: 54, tone: .coral, feel: nil))
                .accessibilityIdentifier("roll.close")
                .accessibilityLabel(L("a11y.close"))
            Spacer()
            Text(verbatim: items.count == 1 ? L("roll.count.one") : String(format: L("roll.count"), items.count)).font(Clay.font(13, .heavy)).foregroundStyle(Color.white)
                .lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal, 10).frame(height: 28)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
                .background(Capsule().fill(Color.black.opacity(0.55)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                .accessibilityIdentifier("roll.title")
            Spacer()
            Button {
                wall.toggle()
            } label: { Image(systemName: wall ? "square.grid.3x3.fill" : "pin.fill") }
                .buttonStyle(ClayButtonStyle(size: 40, tone: .cream, lit: wall, feel: .pop))
                .accessibilityIdentifier("roll.wallToggle")
                .accessibilityLabel(wall ? "Grid" : "Memory wall")
                .accessibilityValue(wall ? "wall" : "grid")
            Button {
                favoritesOnly.toggle()
            } label: { Image(systemName: favoritesOnly ? "heart.fill" : "heart") }
                .buttonStyle(ClayButtonStyle(size: 40, tone: .cream, lit: favoritesOnly, feel: .pop))
                .accessibilityIdentifier("roll.filter")
                .accessibilityLabel(favoritesOnly ? L("roll.favorites") : L("roll.all"))
            if !items.isEmpty {
                ShareLink(items: items.filter { !$0.isVideo && !TimeCapsule.sealed($0) }.prefix(20).map { roll.shared($0, frame: settings.printFrame) },
                          preview: { _ in SharePreview(Text(verbatim: L("roll.share"))) }) {
                    ZStack {
                        ClayFill.sky(Capsule())
                        Image(systemName: "square.and.arrow.up").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                    }
                    .frame(width: 58, height: 50)
                    .shadow(color: Clay.shadow.opacity(0.3), radius: 3, y: 3)
                }
                .simultaneousGesture(TapGesture().onEnded { Feedback.shared.play(.share) })
                .accessibilityIdentifier("roll.shareAll")
                .accessibilityLabel(L("roll.share"))
            }
        }
        .frame(height: 64)
    }
}

struct AlbumEmpty: View {
    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            PrintCard(image: nil, develop: 0, width: 120, frame: PrintFrame.current).rotationEffect(.degrees(-4))
                .shadow(color: Color.black.opacity(0.35), radius: 1.2, y: 1)
                .shadow(color: Color.black.opacity(0.3), radius: 9, x: 3, y: 8)
            Text(verbatim: L("roll.empty")).font(Clay.font(15, .semibold)).foregroundStyle(Color.white).multilineTextAlignment(.center)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.55)))
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(30)
    }
}

struct PinBoard: View {
    @EnvironmentObject var roll: RollStore
    let items: [RollItem]
    var live = true
    let open: (RollItem) -> Void

    var body: some View {
        GeometryReader { g in
            let cols = 3
            let spacing: CGFloat = 10
            let w = (g.size.width - 40 - spacing * CGFloat(cols - 1)) / CGFloat(cols)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: spacing), count: cols), spacing: 16) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, it in
                        PinnedPrint(item: it, index: i, width: w, live: live)
                            .onTapGesture { open(it) }
                            .accessibilityElement(children: .ignore)
                            .accessibilityIdentifier("roll.item.\(i)")
                            .accessibilityValue(PinnedPrint.probe(it, roll))
                            .accessibilityLabel(L("a11y.frame") + " \(i + 1)")
                            .accessibilityAddTraits(.isButton)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 40)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

struct PinnedPrint: View {
    /// UI tests (build 60): "<id prefix>:<img|none>" so a test can check order and that no tile is blank.
    static func probe(_ it: RollItem, _ roll: RollStore) -> String {
        LaunchArgs.uiTesting ? "\(it.id.uuidString.prefix(8)):\(roll.thumbnail(it) == nil ? "none" : "img")" : ""
    }
    let item: RollItem
    let index: Int
    let width: CGFloat
    var live = true
    @EnvironmentObject var roll: RollStore

    var body: some View {
        let tilt = [-4.0, 2.5, -1.5, 3.5, -3.0, 1.5, 4.0, -2.0, 2.0][index % 9]
        let pin = index % 3 == 1 ? Clay.sky : Clay.coral
        ZStack(alignment: .top) {
            RollPrint(item: item, image: roll.thumbnail(item), width: width)
                // build 42: a video print plays silently in a loop as the card
                .overlay { if item.isVideo && live { LivePrintLayer(item: item, width: width) } }
                // build 60 (owner): the play mark stays on a video print in the grid too (the loop covered it)
                .overlay {
                    if item.isVideo && live && item.unlockAt.map({ $0 <= Date() }) ?? true {
                        let r = item.framed == true ? CGRect(x: 0, y: 0, width: width, height: PrintCard.height(for: width)) : PrintGeo.window(width)
                        Image(systemName: "play.circle.fill").font(.system(size: width * 0.88 * 0.2))
                            .foregroundStyle(Color.white.opacity(0.85)).shadow(color: .black.opacity(0.25), radius: 2)
                            .position(x: r.midX, y: r.midY)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                // build 18: a contact shadow plus a soft lifted shadow (the print curls off the board a little)
                .compositingGroup()
                .shadow(color: Color.black.opacity(0.4), radius: 1, x: 0, y: 1)
                .shadow(color: Color.black.opacity(0.32), radius: 7, x: 2.5, y: 6)
                .overlay(alignment: .bottomTrailing) {
                    if item.favorite {
                        Image(systemName: "heart.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(Clay.coral).padding(6)
                    }
                }
            // push pin
            ZStack {
                Circle().fill(Color.black.opacity(0.2)).frame(width: 12, height: 12).offset(x: 1.5, y: 3).blur(radius: 1.5)
                Circle().fill(RadialGradient(colors: [pin.opacity(0.7), pin], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 1, endRadius: 8))
                    .frame(width: 14, height: 14)
                Circle().fill(Color.white.opacity(0.7)).frame(width: 4, height: 4).offset(x: -2, y: -2)
            }
            .offset(y: -5)
        }
        .rotationEffect(.degrees(tilt))
    }
}

/// One print, big, with favourite / share / delete. Swipe for the next one.
struct PrintDetail: View {
    let items: [RollItem]
    let start: RollItem
    let close: () -> Void
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    @State private var current: UUID?
    @State private var confirmDelete = false
    @State private var decorating = false
    @State private var writing = false
    @State private var flipping = false
    @State private var sealing = false

    var body: some View {
        ZStack {
            Clay.backdrop.ignoresSafeArea()
            TabView(selection: $current) {
                ForEach(items) { item in
                    DetailPage(item: item).tag(Optional(item.id))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            VStack {
                HStack {
                    Button(action: close) { Image(systemName: "xmark") }
                        .buttonStyle(ClayButtonStyle(size: 46, tone: .coral, feel: nil))
                        .accessibilityIdentifier("roll.detail.close")
                        .accessibilityLabel(L("a11y.close"))
                    Spacer()
                    if let it = currentItem {
                        Text(verbatim: LookLibrary.shared.look(at: LookLibrary.shared.index(of: it.lookID)).name)
                            .font(Clay.font(13, .heavy)).foregroundStyle(Clay.ink)
                            .padding(.horizontal, 12).frame(height: 30)
                            .background(Capsule().fill(Clay.creamLight))
                            .shadow(color: Clay.shadow.opacity(0.2), radius: 2, y: 2)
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
                    DetailActions(item: currentItem, confirmDelete: $confirmDelete, decorate: $decorating, write: $writing, flipbook: $flipping, seal: $sealing)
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
            if model.albumRoute == "decorate" {
                model.albumRoute = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { decorating = true }
            }
            if model.albumRoute == "write" {
                model.albumRoute = nil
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
        .sheet(isPresented: $sealing) {
            if let it = currentItem {
                CapsuleSheet(item: it) { sealing = false }
                    .environmentObject(roll)
                    .presentationDetents([.large])
                    .presentationBackground(Clay.creamUI)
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
                        .shadow(color: Clay.shadow.opacity(0.3), radius: 14, y: 10)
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
                    .shadow(color: Clay.shadow.opacity(0.3), radius: 14, y: 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.top, topBand)
                    .padding(.bottom, bottomBand)
            } else if let bare = shown ?? bareThumb {
                // build 27 (owner): "Photo only" shows the bare photo, exactly what save / share hand out
                Image(uiImage: bare).resizable().scaledToFit()
                    .frame(maxWidth: size.width - 32, maxHeight: size.height - topBand - bottomBand)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .shadow(color: Clay.shadow.opacity(0.3), radius: 14, y: 10)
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
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        HStack(spacing: 8) {
            if let it = item, TimeCapsule.sealed(it) {
                // photo fun: a sealed time capsule can only wait (or be removed)
                Label { Text(verbatim: "Sealed until \(TimeCapsule.dateText(it.unlockAt ?? Date()))") } icon: { Image(systemName: "hourglass") }
                    .font(Clay.font(14, .heavy)).foregroundStyle(Clay.ink)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityIdentifier("roll.sealedNote")
                Button { confirmDelete = true } label: { Image(systemName: "trash") }
                    .buttonStyle(ClayButtonStyle(size: 44, tone: .coral, feel: .button))
                    .accessibilityIdentifier("roll.delete")
                    .accessibilityLabel(L("roll.delete"))
            } else if let it = item {
                Button { roll.toggleFavorite(it.id) } label: { Image(systemName: it.favorite ? "heart.fill" : "heart") }
                    .buttonStyle(ClayButtonStyle(size: 44, tone: .cream, lit: it.favorite, feel: .like))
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
                if !it.isVideo && it.strip != true {
                    // photo fun: write on the print's bottom border with a marker
                    Button { write = true } label: { Image(systemName: "pencil.tip") }
                        .buttonStyle(ClayButtonStyle(size: 44, tone: .cream, feel: .pop))
                        .accessibilityIdentifier("roll.write")
                        .accessibilityLabel("Write on the print")
                }
                if it.strip != true {
                    // decorate: the editor (photos, and videos since build 41)
                    Button { decorate = true } label: { Image(systemName: "face.smiling.inverse") }
                        .buttonStyle(ClayButtonStyle(size: 44, tone: .cream, feel: .pop))
                        .accessibilityIdentifier("roll.decorate")
                        .accessibilityLabel(L("roll.decorate"))
                }
                if it.isVideo {
                    // build 42: flip through the clip as a stack of prints
                    Button { flipbook = true } label: { Image(systemName: "book.pages.fill") }
                        .buttonStyle(ClayButtonStyle(size: 44, tone: .cream, feel: .pop))
                        .accessibilityIdentifier("roll.flipbook")
                        .accessibilityLabel("Flipbook")
                }
                if !it.isVideo {
                    // photo fun: time capsule (seal the print until a day you choose)
                    Button { seal = true } label: { Image(systemName: "hourglass") }
                        .buttonStyle(ClayButtonStyle(size: 44, tone: .cream, feel: .pop))
                        .accessibilityIdentifier("roll.capsule")
                        .accessibilityLabel("Time capsule")
                }
                Button { confirmDelete = true } label: { Image(systemName: "trash") }
                    .buttonStyle(ClayButtonStyle(size: 44, tone: .coral, feel: .button))
                    .accessibilityIdentifier("roll.delete")
                    .accessibilityLabel(L("roll.delete"))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 70)
        .background(Capsule().fill(Clay.creamLight.opacity(0.9)).shadow(color: Clay.shadow.opacity(0.2), radius: 8, y: 4))
    }

    private var shareFace: some View {
        ZStack {
            ClayFill.sky(Circle())
            Image(systemName: "square.and.arrow.up").font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
        }
        .frame(width: 54, height: 54)
        .shadow(color: Clay.shadow.opacity(0.3), radius: 3, y: 3)
    }
}
