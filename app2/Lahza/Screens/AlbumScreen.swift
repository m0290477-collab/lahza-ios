import AVFoundation
import ImageIO
import Photos
import SwiftUI

/// UI tests: "<id prefix>:<img|none>" so a test can check order and that no tile is blank.
enum AlbumProbe {
    static func value(_ it: RollItem, _ roll: RollStore) -> String {
        LaunchArgs.uiTesting ? "\(it.id.uuidString.prefix(8)):\(roll.thumbnail(it) == nil ? "none" : "img")" : ""
    }
}

/// The capture date written on each print (F5): the Photos asset's creation date, else the photo's EXIF date,
/// else the moment Lahza recorded the shot. Read off the main thread, cached.
final class CaptureDates: ObservableObject {
    static let shared = CaptureDates()
    @Published private(set) var dates: [UUID: Date] = [:]
    @Published private(set) var durations: [UUID: Double] = [:]
    private var asked = Set<UUID>()
    private let q = DispatchQueue(label: "lahza.dates", qos: .utility)

    func load(_ it: RollItem, url: URL) {
        guard !asked.contains(it.id) else { return }
        asked.insert(it.id)
        q.async { [weak self] in
            var d: Date?
            if let a = it.assetID, [.authorized, .limited].contains(PHPhotoLibrary.authorizationStatus(for: .readWrite)) {
                d = PHAsset.fetchAssets(withLocalIdentifiers: [a], options: nil).firstObject?.creationDate
            }
            if d == nil, !it.isVideo, let src = CGImageSourceCreateWithURL(url as CFURL, nil),
               let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
               let exif = p[kCGImagePropertyExifDictionary] as? [CFString: Any], let s = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
                let f = DateFormatter(); f.dateFormat = "yyyy:MM:dd HH:mm:ss"; f.locale = Locale(identifier: "en_US_POSIX")
                d = f.date(from: s)
            }
            let date = d ?? it.date
            var dur: Double?
            if it.isVideo { dur = CMTimeGetSeconds(AVURLAsset(url: url).duration) }
            DispatchQueue.main.async {
                self?.dates[it.id] = date
                if let dur, dur.isFinite { self?.durations[it.id] = dur }
            }
        }
    }

    static func text(_ d: Date, form: DateForm) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        switch form {
        case .handwritten, .calligraphy: f.dateFormat = "d MMM yyyy"
        case .typed, .stencil: f.dateFormat = "dd.MM.yyyy"
        case .engraved: f.dateFormat = "d MMMM yyyy"
        case .lcd, .splitflap: f.dateFormat = "yy MM dd"
        }
        let s = f.string(from: d)
        return form == .stencil || form == .engraved || form == .splitflap ? s.uppercased() : s
    }

    static func font(_ form: DateForm, _ size: CGFloat) -> Font {
        switch form {
        case .handwritten: return WorldFonts.font("Kalam-Bold", size)
        case .typed: return WorldFonts.font("SpecialElite-Regular", size)
        case .calligraphy: return WorldFonts.font("GreatVibes-Regular", size * 1.25)
        case .splitflap: return WorldFonts.font("Bungee-Regular", size * 0.85)
        case .lcd: return .system(size: size * 0.9, weight: .bold, design: .monospaced)
        case .engraved: return W.display(size * 0.8)
        case .stencil: return W.font(size, .heavy)
        }
    }
}

/// The album: each world presents prints its own way (board surface, attachment, layout, the capture date in the
/// world's form). Tap a print to open it.
struct AlbumScreen: View {
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var router: Router
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var store: WorldStore
    @State private var favoritesOnly = false
    @State private var selected: RollItem?
    @AppStorage("album.wall") private var wall = false

    private var items: [RollItem] { favoritesOnly ? roll.items.filter { $0.favorite } : roll.items }

    var body: some View {
        ZStack {
            AlbumBoard()
            VStack(spacing: 0) {
                AlbumHeader(favoritesOnly: $favoritesOnly, wall: $wall, items: items) {
                    model.feel.play(.pop)
                    router.showRoll = false
                }
                .padding(.horizontal, 18).padding(.top, 8)
                if items.isEmpty {
                    EmptyState(text: "No prints yet. Take one.")
                } else if wall {
                    MemoryWall(items: items) { it in model.feel.play(.printSlide); selected = it }
                } else {
                    AlbumLayoutView(items: items, live: selected == nil) { it in model.feel.play(.printSlide); selected = it }
                }
            }
            if let s = selected {
                PrintViewer(items: items, start: s) { model.feel.play(.pop); selected = nil }
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(W.spring, value: selected?.id)
        .onAppear {
            roll.warmThumbnails(items)
            if router.albumRoute == "decorate" || router.albumRoute == "write", let first = items.first { selected = first }
            if router.albumRoute == "detail-video" { router.albumRoute = nil; selected = items.first(where: { $0.isVideo }) }
            if router.albumRoute == "detail-photo" { router.albumRoute = nil; selected = items.first(where: { !$0.isVideo }) }
        }
        // a container element, so the screen's id does not replace its buttons' own ids (roll.close, roll.decorate…)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("roll.screen")
    }
}

/// The board: the world's surface texture full screen, lit from above.
struct AlbumBoard: View {
    @EnvironmentObject var store: WorldStore
    var body: some View {
        ZStack {
            (store.world.materials["board"]?.rgb ?? W.panelRGB).color
            if let n = store.world.textures["board"], let img = TextureCache.image(n) {
                Image(uiImage: img).resizable(resizingMode: .tile)
            }
            RadialGradient(colors: [Color.white.opacity(0.10), Color.black.opacity(0.35)], center: .top, startRadius: 40, endRadius: 900)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

extension W {
    /// Ink on the album board.
    static var boardInk: Color { readable(on: world.materials["board"]?.rgb ?? panelRGB, prefer: creamRGB).color }
}

struct AlbumHeader: View {
    @Binding var favoritesOnly: Bool
    @Binding var wall: Bool
    let items: [RollItem]
    let close: () -> Void
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: WorldStore

    var body: some View {
        HStack(spacing: 8) {
            Button(action: close) { Image(systemName: "chevron.left") }
                .buttonStyle(WorldButtonStyle(size: 48, tone: .body, feel: nil))
                .accessibilityIdentifier("roll.close").accessibilityLabel(L("a11y.close"))
            Spacer()
            // "6 prints" on the world's strip (washi tape, plaque, LCD…)
            Text(verbatim: items.count == 1 ? L("roll.count.one") : String(format: L("roll.count"), items.count))
                .font(CaptureDates.font(store.world.parts.dateForm, 16))
                .foregroundStyle(Color(white: 0.12))
                .padding(.horizontal, 14).frame(height: 30)
                .background(TapeStrip(color: W.accent))
                .rotationEffect(.degrees(-1.5))
                .accessibilityIdentifier("roll.title")
            Spacer()
            Button { wall.toggle() } label: { Image(systemName: wall ? "square.grid.3x3.fill" : "pin.fill") }
                .buttonStyle(WorldButtonStyle(size: 40, tone: .panel, lit: wall, feel: .pop))
                .accessibilityIdentifier("roll.wallToggle").accessibilityLabel(wall ? "Grid" : "Memory wall").accessibilityValue(wall ? "wall" : "grid")
            Button { favoritesOnly.toggle() } label: { Image(systemName: favoritesOnly ? "heart.fill" : "heart") }
                .buttonStyle(WorldButtonStyle(size: 40, tone: .panel, lit: favoritesOnly, feel: .pop))
                .accessibilityIdentifier("roll.filter").accessibilityLabel(favoritesOnly ? L("roll.favorites") : L("roll.all"))
            if !items.isEmpty {
                ShareLink(items: items.filter { !$0.isVideo && !TimeCapsule.sealed($0) }.prefix(20).map { roll.shared($0, frame: settings.printFrame) },
                          preview: { _ in SharePreview(Text(verbatim: L("roll.share"))) }) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(W.onAccent)
                        .frame(width: 48, height: 48).background(Circle().fill(W.accent)).shadow(color: .black.opacity(0.3), radius: 3, y: 2)
                }
                .simultaneousGesture(TapGesture().onEnded { Feedback.shared.play(.share) })
                .accessibilityIdentifier("roll.shareAll").accessibilityLabel(L("roll.share"))
            }
        }
        .frame(height: 60)
    }
}

/// A strip of washi tape (translucent, torn ends).
struct TapeStrip: View {
    let color: Color
    var body: some View {
        ZStack {
            Rectangle().fill(color.opacity(0.78))
            Rectangle().fill(LinearGradient(colors: [Color.white.opacity(0.35), Color.white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
        }
        .mask(TornRect())
        .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
    }
}

struct TornRect: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let teeth = 6
        p.move(to: CGPoint(x: r.minX + 3, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - 3, y: r.minY))
        for i in 0...teeth { p.addLine(to: CGPoint(x: r.maxX - (i % 2 == 0 ? 0 : 3), y: r.minY + r.height * CGFloat(i) / CGFloat(teeth))) }
        p.addLine(to: CGPoint(x: r.minX + 3, y: r.maxY))
        for i in 0...teeth { p.addLine(to: CGPoint(x: r.minX + (i % 2 == 0 ? 0 : 3), y: r.maxY - r.height * CGFloat(i) / CGFloat(teeth))) }
        p.closeSubpath()
        return p
    }
}

/// The world's album layout: grid, tilted grid, two columns, scatter, washing lines, salon hang, shelves,
/// constellation, guestbook, slot rows, zig-zag, museum, ledger, crooked.
struct AlbumLayoutView: View {
    let items: [RollItem]
    var live = true
    let open: (RollItem) -> Void
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var store: WorldStore

    var body: some View {
        let layout = store.world.parts.albumLayout
        GeometryReader { g in
            let cols = [.grid2, .guestbook, .salon].contains(layout) ? 2 : 3
            let spacing: CGFloat = layout == .museum ? 22 : (layout == .grid ? 10 : 14)
            let side: CGFloat = 20
            let w = (g.size.width - side * 2 - spacing * CGFloat(cols - 1)) / CGFloat(cols)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: spacing), count: cols), spacing: layout == .lines ? 34 : 22) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, it in
                        BoardPrint(item: it, index: i, width: w * (layout == .salon && i % 3 == 0 ? 1 : 0.92), live: live, layout: layout)
                            .offset(y: offsetY(layout, i))
                            .onTapGesture { open(it) }
                            .accessibilityElement(children: .ignore)
                            .accessibilityIdentifier("roll.item.\(i)")
                            .accessibilityValue(AlbumProbe.value(it, roll))
                            .accessibilityLabel(L("a11y.frame") + " \(i + 1)")
                            .accessibilityAddTraits(.isButton)
                    }
                }
                .padding(.horizontal, side).padding(.top, 18).padding(.bottom, 40)
                .background(alignment: .top) { if layout == .lines { WashingLines(rows: (items.count + cols - 1) / cols, rowH: w * 1.15 + 34 + 22) } }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func offsetY(_ l: AlbumLayout, _ i: Int) -> CGFloat {
        switch l {
        case .zigzag: return i % 2 == 0 ? -8 : 10
        case .constellation: return CGFloat([0, 18, -10, 12, -6, 20][i % 6])
        case .scatter: return CGFloat([0, 14, -8, 6, -12, 10][i % 6])
        default: return 0
        }
    }
}

/// String lines across the board (washing-line / hanging layouts).
struct WashingLines: View {
    let rows: Int
    let rowH: CGFloat
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<max(1, rows), id: \.self) { _ in
                Path { p in p.move(to: CGPoint(x: 0, y: 14)); p.addQuadCurve(to: CGPoint(x: 600, y: 14), control: CGPoint(x: 300, y: 30)) }
                    .stroke(Color(white: 0.9).opacity(0.7), lineWidth: 1.2)
                    .frame(height: rowH)
            }
        }
        .allowsHitTesting(false)
    }
}

/// One print on the board with the world's attachment and its capture date.
struct BoardPrint: View {
    let item: RollItem
    let index: Int
    let width: CGFloat
    var live = true
    let layout: AlbumLayout
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var store: WorldStore
    @ObservedObject private var dates = CaptureDates.shared

    var body: some View {
        let tiltTable: [Double] = [-2.5, 1.8, -1.2, 2.2, -1.8, 1.0, 2.5, -0.8, 1.4]
        let tilt: Double = {
            switch layout {
            case .grid, .museum, .slots, .shelf, .ledger, .guestbook: return 0
            case .scatter, .crooked: return tiltTable[index % 9] * 3
            default: return tiltTable[index % 9]
            }
        }()
        let w = store.world
        VStack(spacing: 6) {
            ZStack(alignment: .top) {
                RollPrint(item: item, image: roll.thumbnail(item), width: width)
                    .overlay { if item.isVideo && live { LivePrintLayer(item: item, width: width) } }
                    .compositingGroup()
                    .shadow(color: Color.black.opacity(0.4), radius: 1, x: 0, y: 1)
                    .shadow(color: Color.black.opacity(0.3), radius: 7, x: 2.5, y: 6)
                    .overlay(alignment: .bottomTrailing) {
                        if item.favorite { Image(systemName: "heart.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(W.accent).padding(6) }
                    }
                AttachmentView(kind: w.parts.attach, width: width, dateText: dateText, form: w.parts.dateForm, video: item.isVideo, duration: duration)
            }
            if [.museum, .ledger, .guestbook, .slots, .shelf].contains(layout) || (w.parts.attach != .washi && w.parts.dateForm != .handwritten) {
                // the date under the print: plaque, typed label, LCD, split-flap, calligraphy
                if !dateText.isEmpty {
                    Text(verbatim: (item.isVideo ? "▶ \(durationText)  " : "") + dateText)
                        .font(CaptureDates.font(w.parts.dateForm, 11))
                        .foregroundStyle(w.parts.dateForm == .lcd ? W.accent : W.boardInk)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 2).fill(Color.black.opacity(w.parts.dateForm == .lcd || w.parts.dateForm == .splitflap ? 0.75 : 0.0)))
                        .accessibilityIdentifier("roll.date.\(index)")
                }
            }
        }
        .rotationEffect(.degrees(tilt))
        .onAppear { dates.load(item, url: roll.url(item)) }
    }

    private var dateText: String { dates.dates[item.id].map { CaptureDates.text($0, form: store.world.parts.dateForm) } ?? "" }
    private var duration: Double? { dates.durations[item.id] }
    private var durationText: String {
        guard let d = duration else { return "" }
        let s = Int(d.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// The world's attachment on top of a print: washi tape with the handwritten date (videos: ▶ + duration),
/// pins, pegs, magnets, corners, bolts, nails, clips, ribbons, pearls, stars, blocks.
struct AttachmentView: View {
    let kind: Attach
    let width: CGFloat
    let dateText: String
    let form: DateForm
    let video: Bool
    let duration: Double?

    var body: some View {
        Group {
            switch kind {
            case .washi, .tape:
                Text(verbatim: tapeText)
                    .font(CaptureDates.font(.handwritten, max(9, width * 0.11)))
                    .foregroundStyle(Color(white: 0.13))
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .padding(.horizontal, 6)
                    .frame(width: width * 0.78, height: max(16, width * 0.17))
                    .background(TapeStrip(color: kind == .tape ? Color.white.opacity(0.6) : W.accent))
                    .rotationEffect(.degrees(-3))
                    .offset(y: -width * 0.07)
            case .peg, .clip:
                RoundedRectangle(cornerRadius: 2).fill(LinearGradient(colors: [Color(red: 0.85, green: 0.7, blue: 0.5), Color(red: 0.65, green: 0.48, blue: 0.3)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 9, height: 26).offset(y: -12)
            case .corner, .stand:
                ZStack {
                    corner.position(x: 6, y: 6)
                    corner.rotationEffect(.degrees(90)).position(x: width - 6, y: 6)
                }
                .frame(width: width, height: 14)
            case .ribbon:
                Image(uiImage: TextureCache.image("w_shared_ribbon") ?? UIImage()).resizable().scaledToFit().frame(width: width * 0.4).colorMultiply(W.accent).offset(y: -14)
            case .star:
                StarShape().fill(W.accent).frame(width: 18, height: 18).offset(y: -8)
            case .heart:
                Image(systemName: "heart.fill").font(.system(size: 15)).foregroundStyle(W.accent).offset(y: -7)
            default:
                // pins, magnets, nails, bolts, pebbles, pearls, zip ties, blocks: a round head in the world's colour
                Circle().fill(RadialGradient(colors: [headColor.opacity(0.7), headColor], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 1, endRadius: 9))
                    .frame(width: kind == .magnet || kind == .block || kind == .pebble ? 18 : 13, height: kind == .magnet || kind == .block || kind == .pebble ? 18 : 13)
                    .shadow(color: .black.opacity(0.35), radius: 1.5, x: 1, y: 2)
                    .offset(y: -5)
            }
        }
        .allowsHitTesting(false)
    }

    private var tapeText: String {
        if video, let d = duration { let s = Int(d.rounded()); return "▶ " + String(format: "%d:%02d", s / 60, s % 60) + (dateText.isEmpty ? "" : "  " + dateText) }
        return dateText
    }

    private var headColor: Color {
        switch kind {
        case .nail, .bolt, .ziptie: return Color(white: 0.55)
        case .pearl: return Color(white: 0.95)
        default: return W.accent
        }
    }

    private var corner: some View {
        Path { p in p.move(to: .zero); p.addLine(to: CGPoint(x: 14, y: 0)); p.addLine(to: CGPoint(x: 0, y: 14)); p.closeSubpath() }
            .fill(W.accent2).frame(width: 14, height: 14)
    }
}

/// A themed empty state (SPEC §6.11): the world's tape strip with one line.
struct EmptyState: View {
    let text: String
    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Text(verbatim: text)
                .font(CaptureDates.font(W.world.parts.dateForm, 18))
                .foregroundStyle(Color(white: 0.12))
                .padding(.horizontal, 22).padding(.vertical, 10)
                .background(TapeStrip(color: W.accent))
                .rotationEffect(.degrees(-2))
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("roll.empty")
    }
}
