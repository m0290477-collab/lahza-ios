import SwiftUI
import UIKit

/// The PRO drawer (B16): Auto / Manual, the five manual knobs (shutter, ISO, white balance, focus, exposure),
/// the look film strip, aids (grid, histogram, zebra, peaking, RAW), lenses + macro, the shot mode and Customize.
/// The same functions in every world; the drawer is made of the world's deck and control materials and opens with
/// the world's spring. Light to open: nothing heavy is built until it is open (the old drawer stalled ~5 s on CI).
struct ProDrawer: View {
    let size: CGSize
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: WorldStore

    var body: some View {
        let c = PartColors(store)
        let r = RoundedRectangle(cornerRadius: 26, style: .continuous)
        VStack(spacing: 8) {
            Capsule().fill(c.ink.color.opacity(0.4)).frame(width: 40, height: 4).padding(.top, 6)
            HStack(spacing: 8) {
                autoManual(c)
                Spacer(minLength: 4)
                ShotModeButton(u: 1.25)
                Button { model.toggleMacro() } label: {
                    WorldPuck(on: engine.macroOn, d: 34) { Image(systemName: "camera.macro").font(.system(size: 14, weight: .bold)) }
                }
                .buttonStyle(SquishStyle())
                .opacity(engine.macroSupported ? 1 : 0.35)
                .accessibilityIdentifier("btn.macro").accessibilityLabel("Macro")
                Button {
                    model.setDrawer(false)
                    model.feel.play(.button)
                    model.router.showCustomize = true
                } label: {
                    WorldPuck(on: false, d: 34) { Image(systemName: "paintpalette.fill").font(.system(size: 14, weight: .bold)) }
                }
                .buttonStyle(SquishStyle())
                .accessibilityIdentifier("btn.customize").accessibilityLabel("Customize")
            }
            HStack(spacing: 4) {
                ForEach(ManualParam.allCases, id: \.self) { p in
                    DrawerKnob(param: p, rotor: model.rotor(p), c: c)
                }
            }
            LookStrip(c: c)
            HStack(spacing: 6) {
                aid("Grid", "grid", $settings.grid, "toggle.grid", c)
                aid("Histogram", "chart.bar.fill", $settings.histogram, "toggle.histogram", c)
                aid("Zebra", "line.diagonal", $settings.zebra, "toggle.zebra", c)
                aid("Peaking", "scope", $settings.peaking, "toggle.peaking", c)
                if engine.rawSupported { aid("RAW", "r.square", $settings.raw, "toggle.raw", c) }
                Spacer(minLength: 0)
                if model.backLenses.count > 1 && !model.isFront { LensChips(u: 0.9, prefix: "lens") }
            }
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 12)
        .frame(width: size.width)
        .background(MaterialSurface(slot: "deck", shape: r, shadow: 1.4))
        .overlay(r.strokeBorder(c.trim.color.opacity(0.6), lineWidth: 1.2))
        .gesture(DragGesture(minimumDistance: 20).onEnded { v in if v.translation.height > 30 { model.setDrawer(false) } })
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drawer.panel")
    }

    private func autoManual(_ c: PartColors) -> some View {
        HStack(spacing: 0) {
            seg("AUTO", !engine.manual) { model.setManualMode(false, sound: true) }
            seg("MAN", engine.manual) { model.setManualMode(true, sound: true) }
        }
        .padding(3)
        .background(Capsule().fill(Color.black.opacity(0.35)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("toggle.auto")
        .accessibilityValue(engine.manual ? "manual" : "auto")
    }

    private func seg(_ t: String, _ on: Bool, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Text(verbatim: t).font(W.font(11, .bold)).tracking(1.2)
                .foregroundStyle(on ? W.onAccent : Color.white.opacity(0.8))
                .padding(.horizontal, 12).frame(minHeight: 36)
                .background(Capsule().fill(on ? W.accent : Color.clear))
                .contentShape(Capsule())
        }
        .buttonStyle(SquishStyle())
    }

    private func aid(_ name: String, _ icon: String, _ b: Binding<Bool>, _ id: String, _ c: PartColors) -> some View {
        Button {
            b.wrappedValue.toggle()
            model.toggleAid(b.wrappedValue)
        } label: {
            WorldPuck(on: b.wrappedValue, d: 34) { Image(systemName: icon).font(.system(size: 13, weight: .bold)) }
        }
        .buttonStyle(SquishStyle())
        .accessibilityIdentifier(id)
        .accessibilityLabel(name)
        .accessibilityValue(b.wrappedValue ? "on" : "off")
    }
}

/// One manual knob: drag around (or up / down) to step through the camera's real values.
struct DrawerKnob: View {
    let param: ManualParam
    @ObservedObject var rotor: DetentRotor
    let c: PartColors
    @EnvironmentObject var model: CameraControls
    @State private var last: CGFloat = 0
    @State private var dragging = false

    var body: some View {
        let n = max(2, rotor.count)
        let angle = rotor.position / Double(n - 1) * 270 - 135
        VStack(spacing: 3) {
            Text(verbatim: title).font(W.font(8, .semibold)).tracking(1.2).foregroundStyle(c.ink.color.opacity(0.85))
            KnobFace(d: 46, rgb: c.dial, knurl: true, index: c.lens, angle: angle)
                .frame(width: 52, height: 52)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 1)
                    .onChanged { v in
                        if !dragging { dragging = true; last = 0; rotor.beginDrag() }
                        let t = v.translation.width - v.translation.height
                        rotor.drag(by: Double((t - last) / 14))
                        last = t
                    }
                    .onEnded { _ in dragging = false; rotor.endDrag(velocity: 0) })
            Text(verbatim: model.knobLabel(param)).font(W.font(10, .bold)).monospacedDigit()
                .foregroundStyle(c.ink.color).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("knob.\(param.rawValue)")
        .accessibilityLabel(title)
        .accessibilityValue(model.knobLabel(param))
        .accessibilityAdjustableAction { d in rotor.step(d == .increment ? 1 : -1) }
    }

    private var title: String {
        switch param {
        case .shutter: return "SHUTTER"
        case .iso: return "ISO"
        case .wb: return "WB"
        case .focus: return "FOCUS"
        case .ev: return "EV"
        }
    }
}

/// The looks as a strip of film frames (swatches), the current one lit.
struct LookStrip: View {
    let c: PartColors
    @EnvironmentObject var model: CameraControls

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 6) {
                    ForEach(model.visibleLooks, id: \.id) { look in
                        let on = look.id == model.look.id
                        Button { model.selectLook(id: look.id) } label: {
                            VStack(spacing: 2) {
                                Group {
                                    if let img = LookSwatch.image(look.id) { Image(uiImage: img).resizable().scaledToFill() } else { Color.gray }
                                }
                                .frame(width: 50, height: 36).clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(on ? c.lens.color : Color.clear, lineWidth: 2))
                                Text(verbatim: look.name).font(W.font(8, .semibold)).foregroundStyle(c.ink.color.opacity(on ? 1 : 0.7)).lineLimit(1)
                                    .frame(width: 54)
                            }
                            .padding(3)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.55)))
                        }
                        .buttonStyle(SquishStyle())
                        .id(look.id)
                        .accessibilityIdentifier("look.\(look.id)")
                        .accessibilityLabel(look.name)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 2)
            }
            .frame(height: 58)
            .onAppear { proxy.scrollTo(model.look.id, anchor: .center) }
        }
    }
}
