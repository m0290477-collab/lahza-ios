import SwiftUI

// MARK: manual parameter strip

struct ParamStrip: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Group {
            if engine.manual {
                HStack(spacing: 6) {
                    ForEach(ManualParam.allCases) { p in ParamChip(param: p) }
                }
            } else {
                HStack(spacing: 8) {
                    Text(verbatim: L("mode.auto"))
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .latinTracking(1.5)
                        .engraved(settings.theme)
                    Text(verbatim: "·").engraved(settings.theme, soft: true)
                    Text(verbatim: L("ring.exposure"))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .latinTracking(1.0)
                        .engraved(settings.theme, soft: true)
                }
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("strip.auto")
            }
        }
        .frame(height: 38)
    }
}

struct ParamChip: View {
    let param: ManualParam
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let on = model.param == param
        Button { model.selectParam(param) } label: {
            VStack(spacing: 1) {
                Text(verbatim: L("param.\(param.rawValue)"))
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .latinTracking(0.8)
                Text(verbatim: CameraEngine.label(param, engine.manualValue(param)))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(on ? settings.theme.accentColor : settings.theme.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.black.opacity(on ? 0.5 : 0.1)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(settings.theme.highlight, lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("chip.\(param.rawValue)")
    }
}

// MARK: exposure ring

struct ExposureRingView: View {
    let width: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    @State private var last: CGFloat = 0
    @State private var dragging = false
    private let height: CGFloat = 62

    private var ptsPerDetent: CGFloat {
        width / 2 * CGFloat(sin(Double(RingPart.step)) / sin(Double(RingPart.visibleHalfAngle)))
    }

    var body: some View {
        ZStack {
            SceneHost(part: model.ringPart)
            RingLabels(rotor: model.ringRotor, values: model.ringValues, param: model.currentParam,
                       width: width, height: height, theme: settings.theme)
        }
        .frame(width: width, height: height)
        .environment(\.layoutDirection, .leftToRight)
        .onAppear { model.ringPart.setAspect(width: width, height: height) }
        .contentShape(Rectangle())
        .gesture(drag)
        .simultaneousGesture(SpatialTapGesture().onEnded { v in
            model.ringRotor.step(v.location.x > width / 2 ? 1 : -1)
        })
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("ring.exposure")
        .accessibilityLabel(L("ring.exposure"))
        .accessibilityValue(currentLabel)
        .accessibilityAdjustableAction { dir in
            model.ringRotor.step(dir == .increment ? 1 : -1)
        }
    }

    private var currentLabel: String {
        let v = model.ringValues
        let i = model.ringRotor.index
        return v.indices.contains(i) ? CameraEngine.label(model.currentParam, v[i]) : ""
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { v in
                if !dragging { dragging = true; last = 0; model.ringRotor.beginDrag() }
                let dx = v.translation.width - last
                last = v.translation.width
                model.ringRotor.drag(by: Double(-dx / ptsPerDetent))
            }
            .onEnded { v in
                last = 0
                dragging = false
                model.ringRotor.endDrag(velocity: Double(-v.velocity.width / ptsPerDetent))
            }
    }
}

struct RingLabels: View {
    @ObservedObject var rotor: DetentRotor
    let values: [Double]
    let param: ManualParam
    let width: CGFloat
    let height: CGFloat
    let theme: MetalTheme

    var body: some View {
        let p = rotor.position
        ZStack {
            ForEach(visible(p), id: \.self) { i in
                RingLabel(text: CameraEngine.label(param, values[i]), index: i, position: p,
                          width: width, height: height, theme: theme, current: i == rotor.index)
            }
        }
        .frame(width: width, height: height)
        .allowsHitTesting(false)
    }

    private func visible(_ p: Double) -> [Int] {
        values.indices.filter { abs(Double($0) - p) < 7.2 && AppModel.isMajor(param, values, $0) }
    }
}

struct RingLabel: View {
    let text: String
    let index: Int
    let position: Double
    let width: CGFloat
    let height: CGFloat
    let theme: MetalTheme
    let current: Bool

    var body: some View {
        let s = RingPart.screenX(index: index, position: position)
        let facing = max(0, s.facing)
        Text(verbatim: text)
            .font(.system(size: current ? 11.5 : 10, weight: current ? .heavy : .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(current ? theme.accentColor : theme.ink)
            .shadow(color: theme.highlight, radius: 0, x: 0, y: 0.8)
            .fixedSize()
            .scaleEffect(x: max(0.15, facing), y: 1)
            .opacity(pow(facing, 1.8))
            .position(x: width / 2 + CGFloat(s.x) * width / 2, y: height * 0.37)
    }
}
