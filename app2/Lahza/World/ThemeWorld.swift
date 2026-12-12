import SwiftUI
import UIKit

/// One of the 29 cameras as a complete world: palette, materials, fonts, which object each control is, how the
/// album, print, settings and motion behave. Decoded from Worlds/worlds.json (tools/themeworlds/build_worlds.py),
/// the single source for every themed screen. No view hard-codes a theme colour, font, spring or texture.
struct ThemeWorld: Decodable, Identifiable, Equatable {
    let id: String
    let number: Int
    let name: String
    let group: WorldGroup
    let free: Bool
    let variant: Variant
    let palette: Palette
    let materials: [String: Material]
    let fontFiles: FontFiles
    let textures: [String: String]
    let soundPack: String
    let printFrame: String
    let develop: String
    let r1: Parts
    /// Prose kept for reference screens and the store copy (iconVariant, lensTint, screens...).
    let lensTint: String?
    let iconVariant: String?

    static func == (a: ThemeWorld, b: ThemeWorld) -> Bool { a.id == b.id }

    enum WorldGroup: String, Decodable { case classic, mood, occasion }

    enum Variant: String, Decodable, CaseIterable {
        case deck, instant, toy, console, arcade, radio, lever, arch
    }

    struct Palette: Decodable {
        let body: String, body2: String, accent: String, cream: String, ink: String, glow: String
        let bgTop: String, bgBottom: String
        enum CodingKeys: String, CodingKey { case body, body2, accent, cream, ink, glow, bgTop = "bg_top", bgBottom = "bg_bottom" }
    }

    struct Material: Decodable {
        let kind: String
        let color: String
        let color2: String?
        let texture: String
    }

    struct FontFiles: Decodable { let display: String; let label: String }

    struct Bezel: Decodable { let shape: BezelShape; let radius: CGFloat }
    struct Spring: Decodable { let response: Double; let damping: Double }

    struct Parts: Decodable {
        let bezel: Bezel
        let shutter: ShutterKind
        let glyph: Glyph
        let look: LookKind
        let `switch`: SwitchKind
        let counter: CounterKind
        let timer: TimerKind
        let album: AlbumKind
        let nameplate: NameplateKind
        let pro: ProKind
        let ornament: Ornament
        let develop: DevelopStyle
        let albumLayout: AlbumLayout
        let attach: Attach
        let dateForm: DateForm
        let settingsList: SettingsList
        let signature: Signature
        let chooserStage: ChooserStage
        let spring: Spring
    }

    var parts: Parts { r1 }
}

// MARK: - part catalogue (SPEC §4.1). Each raw value is what build_worlds.py writes.

/// Decodes a known case, or `fallback` for a value this build does not know (ThemeWorldDecodeTests fails on it).
protocol WorldCase: RawRepresentable, Decodable, CaseIterable where RawValue == String { static var fallback: Self { get } }
extension WorldCase {
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? Self.fallback
    }
}

enum BezelShape: String, WorldCase { case rrect, tv, oval, circle, arch, mihrab, scallop, jack; static let fallback = BezelShape.rrect }
enum ShutterKind: String, WorldCase {
    case ring, dome, arcade, medallion, knob, lever, lantern, crown, mushroom, candle, bauble, start, countdown, pushbar
    static let fallback = ShutterKind.dome
}
enum Glyph: String, WorldCase { case none, heart, crest, pearl, star, diamond, moon, droplet; static let fallback = Glyph.none }
enum LookKind: String, WorldCase {
    case knurled, roller, gear, bezel, encoder, tuning, rotary, star, astrolabe, splitflap, cauldron, cake, shapes
    static let fallback = LookKind.knurled
}
enum SwitchKind: String, WorldCase { case slide, bubble, pearl, bat, piano, knife, arch, rocker, tab; static let fallback = SwitchKind.slide }
enum CounterKind: String, WorldCase {
    case drum, flip, abacus, window, sevenseg, needle, film, lamps, candles, baubles, roman, lcd, zodiac, splitflap
    static let fallback = CounterKind.drum
}
enum TimerKind: String, WorldCase {
    case key, knob, windup, pusher, redbutton, clockwork, crescent, hourglass, pianokey
    static let fallback = TimerKind.key
}
enum AlbumKind: String, WorldCase {
    case well, fanned, bubble, locket, lightbox, porthole, drawer, niche, crate, stack, slot
    static let fallback = AlbumKind.well
}
enum NameplateKind: String, WorldCase {
    case plaque, sticker, script, cartouche, neon, riveted, ribbon, bonetag, splitflap, engraved, letterpress, stencil, block, plank, tile
    static let fallback = NameplateKind.plaque
}
enum ProKind: String, WorldCase {
    case bar, tab, bead, ribbon, coinflap, bandlever, chain, tassel, spider
    static let fallback = ProKind.bar
}
enum Ornament: String, WorldCase {
    case none, antenna, screws, bow, stripes, crown, web, neon, starfish, stars, rain, grille, crackle, stitching, bubbles, snow,
         crescent, sprinkles, lace, bulbs, studs, tassel, sparkle
    static let fallback = Ornament.none
}
enum DevelopStyle: String, WorldCase {
    case slideUp, slideDown, sideTicket, springPop, punch, velvetRise, sepiaWarm, scanline, goldTray, strobe, tide, smoke,
         fadeCool, whoosh, recordDrop, snowSettle, lanternWarm, confetti, goldSparkle, veil, fireworks, emboss
    static let fallback = DevelopStyle.slideUp
    /// Seconds from blank to fully developed (SPEC §6.2: 2.8–3.6 s; Sad's slow fade the longest).
    var duration: Double {
        switch self {
        case .fadeCool: return 3.6
        case .punch, .whoosh, .strobe: return 2.8
        case .slideDown: return 3.2
        default: return 3.2
        }
    }
}
enum AlbumLayout: String, WorldCase {
    case grid, tilted, grid2, scatter, lines, salon, shelf, constellation, guestbook, slots, zigzag, museum, ledger, crooked
    static let fallback = AlbumLayout.tilted
}
enum Attach: String, WorldCase {
    case washi, peg, magnet, pushpin, corner, ribbon, bolt, nail, clip, pebble, pin, tape, ziptie, paperclip, heart, pearl, star, block, stand
    static let fallback = Attach.pushpin
}
enum DateForm: String, WorldCase { case handwritten, typed, engraved, stencil, lcd, splitflap, calligraphy; static let fallback = DateForm.handwritten }
enum SettingsList: String, WorldCase { case grouped, cards, ledger; static let fallback = SettingsList.grouped }
enum Signature: String, WorldCase {
    case ejectDownFlickUp, tuneNeedle, twoStage, wobbleAntenna, heartbeatHold, advanceLever, crownExposure, tiltCrown, guardSlam,
         creakyLever, strobeBeat, longExposureHold, constellationDial, wipeRain, burstHold, porcelainTink, letterpressHints,
         jukeboxDrop, musicBoxTimer, spiderPull, iftarGlow, blowToShoot, patternReveal, guestbook, splitFlapCountdown, bigTargets,
         tasselSway, ringBoxLid
    static let fallback = Signature.twoStage
}
enum ChooserStage: String, WorldCase { case turntable, shelf, tray, podium, ringbox; static let fallback = ChooserStage.turntable }

/// Material kinds (SPEC §5): how a surface catches light.
enum SheenKind { case sharp, satin, soft }
extension ThemeWorld.Material {
    var sheen: SheenKind {
        switch kind {
        case "brushed", "anodized", "chrome", "gold", "rosegold", "brass", "silver", "pewter", "lacquer", "gloss", "ceramic",
             "enamel", "diamond", "pearl", "ice", "neon", "glitter", "marble", "frost":
            return .sharp
        case "satin", "carbon", "leather", "wood", "bone", "terrazzo", "stone", "soft", "matte":
            return .satin
        default:
            return .soft
        }
    }
    var isMetal: Bool { ["brushed", "anodized", "chrome", "gold", "rosegold", "brass", "silver", "pewter"].contains(kind) }
    var rgb: RGB { RGB(hex: color) }
    var rgb2: RGB { color2.map { RGB(hex: $0) } ?? rgb.tone(-0.14) }
}

// MARK: - the catalogue

enum WorldCatalog {
    struct File: Decodable { let schema: Int; let themes: [ThemeWorld] }

    /// All 29 worlds in the app's order: the 12 moods, the 7 classics, the 10 occasions (by their numbers).
    static let all: [ThemeWorld] = load()

    static func load(bundle: Bundle = .main) -> [ThemeWorld] {
        guard let u = bundle.url(forResource: "worlds", withExtension: "json"), let d = try? Data(contentsOf: u),
              let f = try? JSONDecoder().decode(File.self, from: d) else { return [] }
        return f.themes.sorted { $0.number < $1.number }
    }

    static func world(_ id: String) -> ThemeWorld? { all.first { $0.id == id } }
    static var fallback: ThemeWorld { world("coral") ?? all[0] }

    static func index(of id: String) -> Int { all.firstIndex { $0.id == id } ?? 0 }

    /// The camera's own photo look (occasion cameras); nil = keep the person's look.
    static func ownLook(_ id: String) -> String? {
        ["christmas": "fireside", "halloween": "pumpkin_night", "ramadan": "lantern_glow", "birthday": "frosting",
         "kids": "crayon_pop", "graduation": "honor_roll", "engagement": "rose_glow", "eid": "eid_morning",
         "wedding": "veil", "newyear": "midnight_spark"][id]
    }
}

extension RGB {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        let v = UInt32(s, radix: 16) ?? 0x808080
        self.init(Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }
}
