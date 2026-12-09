import AVFoundation
import AVKit
import SwiftUI
import UIKit

/// The whole screen is the camera body: leather, chrome trim, top deck, viewfinder window, lower deck.
struct CameraScreen: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        GeometryReader { geo in
            CameraBody(size: geo.size, insets: Insets.current)
        }
        .ignoresSafeArea()
        .onCameraCaptureEvent { event in
            if event.phase == .ended { model.fireShutter() }
        }
        .sheet(isPresented: $model.showSettings) {
            SettingsSheet()
                .environmentObject(model)
                .environmentObject(settings)
                .environmentObject(model.engine)
                .presentationDetents([.medium, .large])
                .presentationBackground { LeatherBody(theme: settings.theme) }
                .presentationCornerRadius(26)
        }
        .sheet(isPresented: $model.showLooks) {
            LookPickerSheet()
                .environmentObject(model)
                .environmentObject(settings)
                .presentationDetents([.height(360)])
                .presentationBackground { LeatherBody(theme: settings.theme) }
                .presentationCornerRadius(26)
        }
        .fullScreenCover(isPresented: $model.showRoll) {
            RollView()
                .statusBarHidden(true)
                .environmentObject(model)
                .environmentObject(model.roll)
                .environmentObject(settings)
        }
    }
}

enum Insets {
    static var current: UIEdgeInsets {
        let w = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        var i = w?.safeAreaInsets ?? UIEdgeInsets(top: 47, left: 0, bottom: 34, right: 0)
        if i.top < 20 { i.top = 24 }
        return i
    }
}

struct CameraBody: View {
    let size: CGSize
    let insets: UIEdgeInsets
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let w = size.width
        let u = min(1.12, max(0.8, w / 402))
        let topH = insets.top + 134 * u
        let lowerH = 122 * u + 136 * u + max(10, insets.bottom * 0.85)
        ZStack(alignment: .top) {
            LeatherBody(theme: settings.theme)
            VStack(spacing: 0) {
                TopDeck(u: u, width: w, top: insets.top).frame(height: topH)
                ChromeBar().frame(height: 5 * u)
                ViewfinderWindow(u: u)
                    .padding(.horizontal, 14 * u)
                    .padding(.vertical, 9 * u)
                    .frame(maxHeight: .infinity)
                ChromeBar().frame(height: 5 * u)
                VStack(spacing: 0) {
                    LowerDeckTop(u: u, width: w)
                    KnobRow(u: u, width: w)
                }
                .frame(height: lowerH, alignment: .top)
            }
            BodyEdges(u: u, lugY: (topH + 5 * u + size.height - lowerH - 5 * u) / 2)
        }
        .frame(width: size.width, height: size.height)
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Chrome edges of the body on both sides.
struct BodyEdges: View {
    let u: CGFloat
    let lugY: CGFloat
    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack {
                ChromeBar(vertical: true).frame(width: 5 * u)
                Spacer()
                ChromeBar(vertical: true).frame(width: 5 * u)
            }
            HStack {
                StrapLug(u: u)
                Spacer()
                StrapLug(u: u).scaleEffect(x: -1, y: 1)
            }
            .offset(y: lugY - 17 * u)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Chrome strap lug on the side of the body, as on a real camera.
struct StrapLug: View {
    let u: CGFloat
    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 4 * u).fill(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom))
                .frame(width: 13 * u, height: 34 * u)
            Capsule().fill(Color.black.opacity(0.75)).frame(width: 4 * u, height: 16 * u).offset(x: 6 * u)
        }
        .shadow(color: .black.opacity(0.6), radius: 2, x: 1, y: 2)
    }
}
