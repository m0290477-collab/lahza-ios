import AVKit
import SwiftUI

/// The roll as a contact sheet: strips of film (three frames each) with sprocket holes and edge print.
struct RollView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var settings: AppSettings
    @State private var favoritesOnly = false
    @State private var selected: RollItem?

    private var items: [RollItem] { favoritesOnly ? roll.items.filter { $0.favorite } : roll.items }

    var body: some View {
        ZStack {
            ContactPaper()
            VStack(spacing: 10) {
                RollHeader(count: items.count, favoritesOnly: $favoritesOnly) { model.showRoll = false }
                    .padding(.horizontal, 16)
                if items.isEmpty {
                    RollEmpty()
                } else {
                    ContactSheet(items: items) { selected = $0 }
                }
            }
            if let s = selected {
                RollDetail(items: items, start: s) { selected = nil }
                    .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .animation(.easeOut(duration: 0.2), value: selected?.id)
    }
}

/// Dark warm photo paper under the strips.
struct ContactPaper: View {
    var body: some View {
        ZStack {
            Color(red: 0.075, green: 0.068, blue: 0.06)
            if let tile = Art.image("leather_black.jpg") {
                Image(uiImage: tile).resizable(resizingMode: .tile).opacity(0.35)
            }
            RadialGradient(colors: [Color(red: 1, green: 0.85, blue: 0.6).opacity(0.10), .clear],
                           center: UnitPoint(x: 0.3, y: 0.15), startRadius: 0, endRadius: 600)
        }
        .ignoresSafeArea()
    }
}

struct RollHeader: View {
    let count: Int
    @Binding var favoritesOnly: Bool
    let close: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ChromeIconButton(system: "chevron.down", id: "roll.close", a11y: L("a11y.close"), action: close)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: L("roll.title")).font(.system(size: 21, weight: .bold))
                Text(verbatim: String(format: L("roll.count"), count)).font(.system(size: 12)).opacity(0.6)
            }
            Spacer()
            Button {
                Feedback.shared.play(.button, intensity: 0.6)
                favoritesOnly.toggle()
            } label: {
                Label(favoritesOnly ? L("roll.favorites") : L("roll.all"), systemImage: favoritesOnly ? "heart.fill" : "heart")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(favoritesOnly ? RetroColor.amber : .white)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Capsule().fill(Color.black.opacity(0.5)))
                    .overlay(Capsule().strokeBorder(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom), lineWidth: 1.2))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("roll.filter")
        }
        .padding(.top, 8)
    }
}

struct RollEmpty: View {
    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            FilmStripShape(frames: 3).frame(width: 240, height: 70).opacity(0.5)
            Text(verbatim: L("roll.empty")).font(.system(size: 15)).opacity(0.7)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

struct ContactSheet: View {
    let items: [RollItem]
    let open: (RollItem) -> Void

    var body: some View {
        let rows = stride(from: 0, to: items.count, by: 3).map { Array(items[$0..<min($0 + 3, items.count)]) }
        ScrollView {
            VStack(spacing: 14) {
                ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
                    FilmStripRow(row: row, firstIndex: r * 3, open: open)
                        .rotationEffect(.degrees(r % 2 == 0 ? -0.5 : 0.4))
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 30)
        }
    }
}

/// One strip of three frames, numbered like a real roll ("12 ▸ 12A") in amber edge print.
struct FilmStripRow: View {
    let row: [RollItem]
    let firstIndex: Int
    let open: (RollItem) -> Void
    @EnvironmentObject var roll: RollStore

    var body: some View {
        VStack(spacing: 0) {
            EdgePrint(left: "LAHZA 400", right: "\(firstIndex + 1) ▸ \(firstIndex + 1)A")
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { k in
                    if k < row.count {
                        FilmFrame(item: row[k])
                            .onTapGesture { open(row[k]) }
                            .accessibilityElement(children: .ignore)
                            .accessibilityIdentifier("roll.item.\(firstIndex + k)")
                            .accessibilityLabel(L("a11y.frame") + " \(firstIndex + k + 1)")
                            .accessibilityAddTraits(.isButton)
                    } else {
                        Color.black.opacity(0.5).aspectRatio(3.0 / 4.0, contentMode: .fit)
                    }
                }
            }
            .padding(.horizontal, 8)
            EdgePrint(left: "\(firstIndex + 2)", right: "SAFETY FILM")
        }
        .background(FilmStripShape(frames: 3))
        .environment(\.layoutDirection, .leftToRight)
        .shadow(color: .black.opacity(0.6), radius: 4, y: 3)
    }
}

struct EdgePrint: View {
    let left: String
    let right: String
    var body: some View {
        HStack {
            Text(verbatim: left)
            Spacer()
            Text(verbatim: right)
        }
        .font(Engrave.font(9, .semibold))
        .foregroundStyle(Color(red: 1.0, green: 0.62, blue: 0.22).opacity(0.85))
        .padding(.horizontal, 26)
        .frame(height: 22)
    }
}

/// Film base with two rows of sprocket holes.
struct FilmStripShape: View {
    let frames: Int
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 3),
                     with: .linearGradient(Gradient(colors: [Color(red: 0.11, green: 0.09, blue: 0.07), Color(red: 0.05, green: 0.04, blue: 0.035)]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            let hw: CGFloat = 7, hh: CGFloat = 9.5, gap: CGFloat = 15
            var x: CGFloat = 6
            while x < size.width - hw {
                for y in [5.0, size.height - 5 - hh] {
                    ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: hw, height: hh), cornerRadius: 1.6),
                             with: .color(Color(red: 0.62, green: 0.58, blue: 0.52).opacity(0.55)))
                }
                x += gap
            }
        }
        .allowsHitTesting(false)
    }
}

struct FilmFrame: View {
    let item: RollItem
    @EnvironmentObject var roll: RollStore

    var body: some View {
        Color.black
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .overlay {
                if let t = roll.thumbnail(item) { Image(uiImage: t).resizable().scaledToFill() }
            }
            .clipped()
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 4) {
                    if item.isVideo { Image(systemName: "video.fill") }
                    if item.favorite { Image(systemName: "heart.fill").foregroundStyle(RetroColor.amber) }
                }
                .font(.system(size: 11, weight: .bold))
                .shadow(color: .black, radius: 2)
                .padding(5)
            }
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
    }
}

struct RollDetail: View {
    let items: [RollItem]
    let start: RollItem
    let close: () -> Void
    @EnvironmentObject var roll: RollStore
    @State private var current: UUID?
    @State private var confirmDelete = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TabView(selection: $current) {
                ForEach(items) { item in
                    RollPage(item: item).tag(Optional(item.id))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            VStack {
                HStack {
                    ChromeIconButton(system: "xmark", id: "roll.detail.close", a11y: L("a11y.close"), action: close)
                    Spacer()
                    if let it = currentItem {
                        Text(verbatim: LookLibrary.shared.look(at: LookLibrary.shared.index(of: it.lookID)).name)
                            .font(.system(size: 13, weight: .semibold)).opacity(0.85)
                            .padding(.horizontal, 10).frame(height: 26)
                            .background(Capsule().fill(Color.black.opacity(0.5)))
                    }
                }
                Spacer()
                RollActions(item: currentItem, confirmDelete: $confirmDelete)
            }
            .padding(14)
        }
        .onAppear { current = start.id }
        .confirmationDialog(L("roll.delete.confirm"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(L("roll.delete"), role: .destructive) { deleteCurrent() }
                .accessibilityIdentifier("roll.delete.confirm")
        } message: {
            Text(verbatim: L("roll.delete.note"))
        }
    }

    private var currentItem: RollItem? {
        roll.items.first(where: { $0.id == current }) ?? roll.items.first(where: { $0.id == start.id })
    }

    private func deleteCurrent() {
        guard let it = currentItem else { return }
        Feedback.shared.play(.endStop)
        let list = roll.items
        let idx = list.firstIndex(where: { $0.id == it.id }) ?? 0
        roll.delete(it.id)
        let rest = roll.items
        if rest.isEmpty { close(); return }
        current = rest[min(idx, rest.count - 1)].id
    }
}

struct RollActions: View {
    let item: RollItem?
    @Binding var confirmDelete: Bool
    @EnvironmentObject var roll: RollStore

    var body: some View {
        HStack(spacing: 26) {
            if let it = item {
                Button {
                    roll.toggleFavorite(it.id)
                } label: {
                    Image(systemName: it.favorite ? "heart.fill" : "heart")
                }
                .buttonStyle(ChromeButtonStyle(size: 46, lit: it.favorite))
                .accessibilityIdentifier("roll.fav")
                .accessibilityLabel(L("roll.favorites"))
                ShareLink(item: roll.url(it)) {
                    ZStack {
                        Art.view("button_small.png").resizable()
                        Image(systemName: "square.and.arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(Color(white: 0.16))
                    }
                    .frame(width: 46, height: 46)
                }
                .simultaneousGesture(TapGesture().onEnded { Feedback.shared.play(.button) })
                .accessibilityIdentifier("roll.share")
                Button { confirmDelete = true } label: { Image(systemName: "trash") }
                    .buttonStyle(ChromeButtonStyle(size: 46))
                    .accessibilityIdentifier("roll.delete")
                    .accessibilityLabel(L("roll.delete"))
            }
        }
        .padding(.horizontal, 22)
        .frame(height: 62)
        .background(Capsule().fill(Color.black.opacity(0.55)))
    }
}

struct RollPage: View {
    let item: RollItem
    @EnvironmentObject var roll: RollStore

    var body: some View {
        Group {
            if item.isVideo {
                VideoPlayer(player: AVPlayer(url: roll.url(item)))
            } else if let img = roll.image(item) {
                Image(uiImage: img).resizable().scaledToFit()
            } else {
                Color.black
            }
        }
        .ignoresSafeArea()
    }
}
