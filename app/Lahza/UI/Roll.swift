import AVKit
import SwiftUI

struct RollView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var roll: RollStore
    @State private var favoritesOnly = false
    @State private var selected: RollItem?

    private var items: [RollItem] { favoritesOnly ? roll.items.filter { $0.favorite } : roll.items }

    var body: some View {
        ZStack {
            Color(white: 0.05).ignoresSafeArea()
            VStack(spacing: 12) {
                RollHeader(count: items.count, favoritesOnly: $favoritesOnly) { model.showRoll = false }
                if items.isEmpty {
                    RollEmpty()
                } else {
                    RollGrid(items: items) { selected = $0 }
                }
            }
            .padding(.horizontal, 14)
            if let s = selected {
                RollDetail(items: items, start: s) { selected = nil }
                    .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .animation(.easeOut(duration: 0.2), value: selected?.id)
        .accessibilityIdentifier("sheet.roll")
    }
}

struct RollHeader: View {
    let count: Int
    @Binding var favoritesOnly: Bool
    let close: () -> Void

    var body: some View {
        HStack {
            Button(action: close) {
                Image(systemName: "chevron.down").font(.system(size: 15, weight: .bold))
                    .frame(width: 36, height: 36).background(Circle().fill(Color.white.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("roll.close")
            .accessibilityLabel(L("a11y.close"))
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: L("roll.title")).font(.system(size: 20, weight: .bold, design: .rounded))
                Text(verbatim: String(format: L("roll.count"), count)).font(.system(size: 12, design: .rounded)).opacity(0.6)
            }
            Spacer()
            Button {
                Feedback.shared.play(.slide, intensity: 0.6)
                favoritesOnly.toggle()
            } label: {
                Label(favoritesOnly ? L("roll.favorites") : L("roll.all"), systemImage: favoritesOnly ? "heart.fill" : "heart")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("roll.filter")
        }
        .padding(.top, 8)
    }
}

struct RollEmpty: View {
    var body: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "camera.aperture").font(.system(size: 40, weight: .light)).opacity(0.5)
            Text(verbatim: L("roll.empty")).font(.system(size: 15, design: .rounded)).opacity(0.7)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

struct RollGrid: View {
    let items: [RollItem]
    let open: (RollItem) -> Void
    @EnvironmentObject var roll: RollStore

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    RollCell(item: item)
                        .onTapGesture { open(item) }
                        .accessibilityIdentifier("roll.item.\(i)")
                        .accessibilityAddTraits(.isButton)
                }
            }
        }
    }
}

struct RollCell: View {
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
                    if item.favorite { Image(systemName: "heart.fill").foregroundStyle(Color(red: 0.95, green: 0.78, blue: 0.42)) }
                }
                .font(.system(size: 11, weight: .bold))
                .padding(6)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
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
                    Button(action: close) {
                        Image(systemName: "xmark").font(.system(size: 14, weight: .bold))
                            .frame(width: 36, height: 36).background(Circle().fill(Color.white.opacity(0.15)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("roll.detail.close")
                    .accessibilityLabel(L("a11y.close"))
                    Spacer()
                    if let it = currentItem {
                        Text(verbatim: LookLibrary.shared.look(at: LookLibrary.shared.index(of: it.lookID)).name)
                            .font(.system(size: 13, weight: .semibold, design: .rounded)).opacity(0.8)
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
        HStack(spacing: 28) {
            if let it = item {
                Button {
                    Feedback.shared.play(.dialTick)
                    roll.toggleFavorite(it.id)
                } label: {
                    Image(systemName: it.favorite ? "heart.fill" : "heart")
                        .foregroundStyle(it.favorite ? Color(red: 0.95, green: 0.78, blue: 0.42) : .white)
                }
                .accessibilityIdentifier("roll.fav")
                ShareLink(item: roll.url(it)) { Image(systemName: "square.and.arrow.up") }
                    .accessibilityIdentifier("roll.share")
                Button { confirmDelete = true } label: { Image(systemName: "trash") }
                    .accessibilityIdentifier("roll.delete")
            }
        }
        .font(.system(size: 20, weight: .semibold))
        .buttonStyle(.plain)
        .padding(.horizontal, 26)
        .frame(height: 52)
        .background(Capsule().fill(Color.white.opacity(0.12)))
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
