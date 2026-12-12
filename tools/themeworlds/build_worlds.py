#!/usr/bin/env python3
"""R1: turns the design ThemeWorlds.json (prose per part) into the app's worlds.json (enum cases the Swift
ThemeWorld decoder knows), and copies each theme's textures, the shared sprites and the fonts into
app2/Lahza/Resources/Worlds with flat, unique names (Xcode flattens resources).

Usage: python3 tools/themeworlds/build_worlds.py [path/to/ThemeWorlds.json]
The mapping is explicit (one table per field); an unknown value fails the script, and ThemeWorldDecodeTests fails
the app build's gate on any case Swift does not know.
"""
import json, os, re, shutil, sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "ThemeWorlds.json")
DESIGN = os.path.dirname(os.path.abspath(SRC))
OUT = os.path.join(REPO, "app2", "Lahza", "Resources", "Worlds")

d = json.load(open(SRC))
themes = d["themes"]


def pick(text, table, field, tid):
    t = text.lower()
    for keys, case in table:
        if any(k in t for k in keys):
            return case
    raise SystemExit(f"{tid}.{field}: no case for {text!r}")


SHUTTER = [(["mushroom"], "mushroom"), (["crown button"], "crown"), (["lever"], "lever"), (["lantern"], "lantern"),
           (["candle"], "candle"), (["bauble"], "bauble"), (["start button"], "start"), (["countdown"], "countdown"),
           (["push bar"], "pushbar"), (["arcade"], "arcade"), (["medallion", "seal button", "solitaire", "brass button"], "medallion"),
           (["knob", "round button"], "knob"), (["collar", "ring"], "ring"), (["dome", "button"], "dome")]
GLYPH = [(["heart"], "heart"), (["ruby crest", "crest seal", "seal"], "crest"), (["pearl"], "pearl"), (["star"], "star"),
         (["diamond", "solitaire"], "diamond"), (["moon"], "moon"), (["droplet"], "droplet")]
LOOK = [(["gear"], "gear"), (["tuning", "scale", "song-selector", "wave-scale"], "tuning"), (["astrolabe"], "astrolabe"),
        (["split-flap"], "splitflap"), (["cauldron"], "cauldron"), (["cake"], "cake"), (["shape-sorter"], "shapes"),
        (["8-point star", "star dial"], "star"), (["encoder", "led-ring", "lap-timer"], "encoder"),
        (["roller"], "roller"), (["bezel ring", "ring-band", "champagne bezel"], "bezel"),
        (["knurled", "guilloche"], "knurled"), (["rotary", "sceptre"], "rotary")]
SWITCH = [(["piano"], "piano"), (["bubble", "candy buttons", "selector buttons"], "bubble"), (["pearl"], "pearl"),
          (["bat toggle"], "bat"), (["knife"], "knife"), (["arched"], "arch"), (["rocker"], "rocker"),
          (["paper tab"], "tab"), (["toggle"], "pearl"), (["slide", "slider"], "slide")]
COUNTER = [(["abacus"], "abacus"), (["7-segment", "led segments"], "sevenseg"), (["lcd"], "lcd"), (["needle"], "needle"),
           (["film frame"], "film"), (["roman"], "roman"), (["zodiac"], "zodiac"), (["baubles"], "baubles"),
           (["candle"], "candles"), (["lamps"], "lamps"), (["split-flap"], "splitflap"), (["drum"], "drum"),
           (["flip digits", "ceramic digits", "letterpress digits", "gold digits"], "flip"),
           (["window", "dial", "meter", "record counter"], "window")]
TIMER = [(["wind-up"], "windup"), (["pusher"], "pusher"), (["red push"], "redbutton"), (["hourglass"], "hourglass"),
         (["piano"], "pianokey"), (["crescent"], "crescent"), (["orrery", "pocket-watch", "bat-wing"], "clockwork"),
         (["countdown"], "redbutton"), (["lever"], "pusher"), (["knob", "rose"], "knob"), (["key"], "key")]
ALBUM = [(["fanned"], "fanned"), (["bubble"], "bubble"), (["locket"], "locket"), (["lightbox"], "lightbox"),
         (["porthole", "record well", "round brass well", "wreath", "cake-plate", "block window"], "porthole"),
         (["drawer", "coffin"], "drawer"), (["niche"], "niche"), (["crate"], "crate"), (["ring-box"], "slot"),
         (["stack"], "stack"), (["frame", "well", "steel box"], "well")]
NAMEPLATE = [(["neon"], "neon"), (["sticker", "decal"], "sticker"), (["script"], "script"), (["cartouche"], "cartouche"),
             (["riveted"], "riveted"), (["ribbon", "banner"], "ribbon"), (["bone"], "bonetag"), (["split-flap"], "splitflap"),
             (["stencil"], "stencil"), (["letterpress"], "letterpress"), (["block letters"], "block"),
             (["plank", "carved wood"], "plank"), (["tile"], "tile"), (["calligraphy"], "script"),
             (["engraved", "etched", "embossed", "constellation"], "engraved"), (["plaque", "plate"], "plaque")]
PRO = [(["coin"], "coinflap"), (["band lever"], "bandlever"), (["pull-ring", "chain"], "chain"), (["tassel"], "tassel"),
       (["spider"], "spider"), (["ribbon"], "ribbon"), (["pull-string", "pull string", "rope"], "bead"),
       (["lever"], "bandlever"), (["bar"], "bar"), (["tab"], "tab")]
DEVELOP = [(["slides down"], "slideDown"), (["sideways", "ticket"], "sideTicket"), (["spring", "pops out with stars"], "springPop"),
           (["punched"], "punch"), (["velvet", "cushion"], "velvetRise"), (["sepia"], "sepiaWarm"), (["scanline"], "scanline"),
           (["gold tray"], "goldTray"), (["strobe"], "strobe"), (["tide"], "tide"), (["smoke"], "smoke"),
           (["slowly fades", "cool to neutral"], "fadeCool"), (["whoosh"], "whoosh"), (["record"], "recordDrop"),
           (["snow"], "snowSettle"), (["lantern"], "lanternWarm"), (["confetti"], "confetti"), (["gold sparkle"], "goldSparkle"),
           (["veil"], "veil"), (["fireworks"], "fireworks"), (["embossed"], "emboss"), (["bleeds"], "scanline"),
           (["valve", "warms"], "sepiaWarm"), (["sparkles in"], "goldSparkle"), (["fades"], "fadeCool"), (["slides up"], "slideUp")]
LAYOUT = [(["washing line", "hanging lines"], "lines"), (["salon"], "salon"), (["shelf"], "shelf"), (["constellation"], "constellation"),
          (["guestbook"], "guestbook"), (["slot rows"], "slots"), (["zig-zag"], "zigzag"), (["museum"], "museum"),
          (["album-page"], "ledger"), (["2-col"], "grid2"), (["big prints"], "grid2"), (["arched gallery"], "grid2"),
          (["scatter"], "scatter"), (["crooked", "odd angles"], "crooked"), (["no tilt", "straight grid"], "grid"),
          (["tilt", "torn"], "tilted"), (["grid"], "grid")]
ATTACH = [(["washi"], "washi"), (["peg"], "peg"), (["magnet"], "magnet"), (["push-pin"], "pushpin"), (["corner"], "corner"),
          (["frames hung"], "ribbon"), (["bolts"], "bolt"), (["nail"], "nail"), (["clips on a fairy"], "clip"),
          (["pebbles"], "pebble"), (["brass pins", "gold pins"], "pin"), (["clear tape"], "tape"), (["zip"], "ziptie"),
          (["paper clips"], "paperclip"), (["heart-shaped"], "heart"), (["ribbons"], "ribbon"), (["pearl"], "pearl"),
          (["star clips"], "star"), (["blocks"], "block"), (["niches", "velvet slots"], "stand")]
DATEFORM = {"coral": "handwritten", "lilac": "handwritten", "funny": "handwritten", "kids": "handwritten", "birthday": "handwritten",
            "chill": "handwritten", "sunny": "handwritten", "mint": "handwritten", "berry": "handwritten", "christmas": "handwritten",
            "sad": "handwritten", "allcream": "typed", "nostalgia": "typed", "horror": "typed", "halloween": "typed",
            "luxury": "engraved", "royal": "engraved", "love": "engraved", "engagement": "engraved", "graduation": "engraved",
            "ramadan": "engraved", "eid": "engraved", "mystery": "engraved", "rage": "stencil", "energy": "lcd", "party": "lcd",
            "night": "lcd", "newyear": "splitflap", "wedding": "calligraphy"}
LIST = [(["separate cards"], "cards"), (["ledger"], "ledger"), (["grouped"], "grouped")]
SIGNATURE = {"coral": "ejectDownFlickUp", "sunny": "tuneNeedle", "mint": "tuneNeedle", "night": "twoStage", "funny": "wobbleAntenna",
             "love": "heartbeatHold", "nostalgia": "advanceLever", "luxury": "crownExposure", "royal": "tiltCrown", "rage": "guardSlam",
             "horror": "creakyLever", "party": "strobeBeat", "chill": "longExposureHold", "mystery": "constellationDial", "sad": "wipeRain",
             "energy": "burstHold", "lilac": "porcelainTink", "allcream": "letterpressHints", "berry": "jukeboxDrop",
             "christmas": "musicBoxTimer", "halloween": "spiderPull", "ramadan": "iftarGlow", "birthday": "blowToShoot", "eid": "patternReveal",
             "wedding": "guestbook", "newyear": "splitFlapCountdown", "kids": "bigTargets", "graduation": "tasselSway",
             "engagement": "ringBoxLid"}
CHOOSER = [(["turntable"], "turntable"), (["shelf"], "shelf"), (["velvet", "cushion", "tray"], "tray"), (["podium", "plinth", "pedestal"], "podium"),
           (["ring"], "ringbox")]
ORNAMENT = [(["antenna"], "antenna"), (["screws"], "screws"), (["bow"], "bow"), (["stripes"], "stripes"), (["crown"], "crown"),
            (["cobweb", "spider web"], "web"), (["neon"], "neon"), (["starfish"], "starfish"), (["stars"], "stars"),
            (["raindrops"], "rain"), (["grille"], "grille"), (["crackle"], "crackle"), (["stitching"], "stitching"),
            (["bubble"], "bubbles"), (["snow"], "snow"), (["crescent"], "crescent"), (["sprinkles"], "sprinkles"),
            (["lace"], "lace"), (["bulb"], "bulbs"), (["studs"], "studs"), (["tassel"], "tassel"), (["sparkle"], "sparkle"),
            (["none"], "none")]
FONTS_DIRS = [os.path.join(DESIGN, "fonts"), os.path.join(DESIGN, "..", "fonts"), "/workspace/work/lahza/fonts",
              "/workspace/work/lahza/design/fonts"]


def bezel(text):
    t = text.lower()
    m = re.search(r"rrect\(r=(\d+)\)", t)
    if m:
        return {"shape": "rrect", "radius": int(m.group(1))}
    for k, c in [("tv(", "tv"), ("jack", "jack"), ("mihrab", "mihrab"), ("scallop", "scallop"), ("circle", "circle"),
                 ("oval", "oval"), ("arch", "arch")]:
        if k in t:
            return {"shape": c, "radius": 36}
    raise SystemExit("bezel " + text)


def spring(text):
    m = re.search(r"response ([\d.]+) damping ([\d.]+)", text)
    return {"response": float(m.group(1)), "damping": float(m.group(2))}


def font_file(name):
    if not name or name.startswith("system"):
        return None
    for dd in FONTS_DIRS:
        p = os.path.join(dd, name)
        if os.path.exists(p):
            return p
    raise SystemExit("font missing: " + name)


def main():
    if os.path.isdir(OUT):
        shutil.rmtree(OUT)
    os.makedirs(OUT)
    fonts = {}
    out = []
    for x in themes:
        tid = x["id"]
        p = x["parts"]
        r = {
            "bezel": bezel(p["viewfinder"]),
            "shutter": pick(p["shutter"], SHUTTER, "shutter", tid),
            "glyph": next((c for k, c in GLYPH if any(s in p["shutter"].lower() for s in k)), "none"),
            "look": pick(p["dial"], LOOK, "dial", tid),
            "switch": pick(p["switches"], SWITCH, "switches", tid),
            "counter": pick(p["counter"], COUNTER, "counter", tid),
            "timer": pick(p["timer"], TIMER, "timer", tid),
            "album": pick(p["album"], ALBUM, "album", tid),
            "nameplate": pick(p["nameplate"], NAMEPLATE, "nameplate", tid),
            "pro": pick(p["pro"], PRO, "pro", tid),
            "ornament": pick(p["ornament"], ORNAMENT, "ornament", tid),
            "develop": pick(x["develop"], DEVELOP, "develop", tid),
            "albumLayout": pick(x["album"]["layout"], LAYOUT, "album.layout", tid),
            "attach": pick(x["album"]["attach"], ATTACH, "album.attach", tid),
            "dateForm": DATEFORM[tid],
            "settingsList": pick(x["settings"]["list"], LIST, "settings.list", tid),
            "signature": SIGNATURE[tid],
            "chooserStage": next((c for k, c in CHOOSER if any(s in x["screens"]["chooser"].lower() for s in k)), "turntable"),
            "spring": spring(x["motion"]["spring"]),
        }
        textures = {}
        for slot, m in x["materials"].items():
            src = os.path.join(DESIGN, "assets", m["texture"])
            name = f"w_{tid}_{slot}.jpg"
            shutil.copy(src, os.path.join(OUT, name))
            textures[slot] = name[:-4]
        ff = {}
        for role in ("display", "label"):
            f = font_file(x["fonts"][role])
            ff[role] = os.path.basename(f)[:-4] if f else "system"
            if f:
                fonts[os.path.basename(f)] = f
        y = dict(x)
        y["r1"] = r
        y["textures"] = textures
        y["fontFiles"] = ff
        out.append(y)
    for extra in ("Kalam-Bold.ttf", "SpecialElite-Regular.ttf", "GreatVibes-Regular.ttf", "Bungee-Regular.ttf"):
        fonts[extra] = font_file(extra)
    for n, f in fonts.items():
        shutil.copy(f, os.path.join(OUT, n))
    shared = os.path.join(DESIGN, "assets", "shared")
    for n in sorted(os.listdir(shared)):
        shutil.copy(os.path.join(shared, n), os.path.join(OUT, "w_shared_" + n))
    for lic in ("OFL.txt",):
        for dd in FONTS_DIRS:
            if os.path.exists(os.path.join(dd, lic)):
                shutil.copy(os.path.join(dd, lic), os.path.join(OUT, "FONT_LICENSES_OFL.txt"))
                break
    json.dump({"schema": 1, "variants": d["variants"], "themes": out}, open(os.path.join(OUT, "worlds.json"), "w"),
              indent=1, ensure_ascii=True)
    print(f"worlds: {len(out)} themes, {len(fonts)} fonts ->", OUT)


main()
