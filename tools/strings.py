# Generates Localizable.strings + InfoPlist.strings (English, Arabic) for Lahza. Run from repo root.
import os

S = {
 "a11y.capture": ("Photo or video", "صورة أو فيديو"),
 "a11y.close": ("Close", "إغلاق"),
 "a11y.dial": ("Film look dial", "قرص الطابع"),
 "a11y.flash": ("Flash", "الفلاش"),
 "a11y.lever": ("Auto or manual", "تلقائي أو يدوي"),
 "a11y.record": ("Record", "تسجيل"),
 "a11y.roll": ("Roll", "اللفة"),
 "a11y.settings": ("Settings", "الإعدادات"),
 "a11y.shutter": ("Shutter", "الغالق"),
 "a11y.stop": ("Stop recording", "إيقاف التسجيل"),
 "a11y.turret": ("Lens", "العدسة"),
 "control.look": ("Look", "الطابع"),
 "lens.back": ("LENS", "العدسة"),
 "lens.front": ("FRONT", "الأمامية"),
 "looks.title": ("Film looks", "طوابع الفيلم"),
 "macro": ("MACRO", "ماكرو"),
 "mode.auto": ("AUTO", "تلقائي"),
 "mode.manual": ("MANUAL", "يدوي"),
 "mode.manual.short": ("M", "يدوي"),
 "mode.photo": ("Photo", "صورة"),
 "mode.video": ("Video", "فيديو"),
 "onb.begin": ("Open the shutter", "افتح الغالق"),
 "onb.camera.t": ("Camera", "الكاميرا"),
 "onb.camera.s": ("To see through the lens and take photos and video.", "لترى من خلال العدسة وتلتقط الصور والفيديو."),
 "onb.mic.t": ("Microphone", "الميكروفون"),
 "onb.mic.s": ("Only when you record video, for its sound.", "فقط عند تسجيل الفيديو، لصوته."),
 "onb.photos.t": ("Save to Photos", "الحفظ في الصور"),
 "onb.photos.s": ("Lahza only adds what you shoot. It never reads your library.", "لحظة تضيف ما تلتقطه فقط، ولا تقرأ مكتبة صورك أبداً."),
 "onb.privacy": ("No accounts, no tracking, no network. Everything stays on your device.", "لا حسابات، لا تتبّع، لا إنترنت. كل شيء يبقى على جهازك."),
 "onb.tagline": ("A camera machined for the moment.", "كاميرا مصنوعة بدقّة للّحظة."),
 "perm.denied.t": ("Camera access is off", "الوصول إلى الكاميرا متوقف"),
 "perm.denied.s": ("Turn on Camera for Lahza in Settings to start shooting.", "فعّل الكاميرا للحظة من الإعدادات لتبدأ التصوير."),
 "perm.open": ("Open Settings", "افتح الإعدادات"),
 "ring.exposure": ("EXPOSURE", "التعريض"),
 "roll.all": ("All", "الكل"),
 "roll.count": ("%d shots", "%d لقطة"),
 "roll.delete": ("Remove from roll", "إزالة من اللفة"),
 "roll.delete.confirm": ("Remove this shot?", "إزالة هذه اللقطة؟"),
 "roll.delete.note": ("It is removed from Lahza's roll. The copy in your Photos library stays.", "تُزال من لفة لحظة فقط، وتبقى نسختها في مكتبة الصور."),
 "roll.empty": ("Your roll is empty.\nWhat you shoot with Lahza appears here.", "اللفة فارغة.\nما تلتقطه بلحظة يظهر هنا."),
 "roll.favorites": ("Favorites", "المفضلة"),
 "roll.title": ("Roll", "اللفة"),
 "settings.title": ("Settings", "الإعدادات"),
 "settings.material": ("Material", "الخامة"),
 "settings.material.note": ("Every finish is free. Change it any time.", "كل الخامات مجانية، غيّرها متى شئت."),
 "settings.capture": ("Capture", "الالتقاط"),
 "settings.format": ("Format", "الصيغة"),
 "settings.raw": ("RAW (ProRAW where available)", "RAW (ProRAW إن توفّر)"),
 "settings.raw.note": ("With RAW on, Lahza saves the RAW file next to a photo with your look applied. No AI processing is added.", "عند تفعيل RAW تحفظ لحظة ملف RAW مع صورة بالطابع الذي اخترته. لا معالجة بالذكاء الاصطناعي."),
 "settings.viewfinder": ("Viewfinder", "عدسة المعاينة"),
 "settings.histogram": ("Histogram", "المدرّج التكراري"),
 "settings.zebra": ("Zebra stripes", "خطوط الزيبرا"),
 "settings.peaking": ("Focus peaking", "إبراز التركيز"),
 "settings.grid": ("Grid", "الشبكة"),
 "settings.feel": ("Feel", "الإحساس"),
 "settings.sounds": ("Mechanical sounds", "الأصوات الميكانيكية"),
 "settings.haptics": ("Haptics", "الاهتزاز اللمسي"),
 "settings.feel.note": ("Every dial and button has its own click and vibration. Sounds follow the silent switch.", "لكل قرص وزر نقرته واهتزازه الخاص. الأصوات تتبع زر الصامت."),
 "settings.lock": ("Lock Screen & Control Center", "شاشة القفل ومركز التحكم"),
 "settings.lock.note": ("Long-press the Lock Screen, tap Customize, then replace a control with Lahza. You can also add Lahza in Control Center, or set it on the Action button or Camera Control.", "اضغط مطولاً على شاشة القفل، ثم تخصيص، واستبدل أحد الأزرار بلحظة. يمكنك أيضاً إضافة لحظة إلى مركز التحكم أو ربطها بزر الإجراءات أو زر التحكم بالكاميرا."),
 "settings.privacy": ("Privacy", "الخصوصية"),
 "settings.privacy.note": ("Lahza collects no data. No analytics, no accounts, no network calls.", "لحظة لا تجمع أي بيانات. لا تحليلات، لا حسابات، لا اتصال بالإنترنت."),
 "settings.privacyLink": ("Privacy policy", "سياسة الخصوصية"),
 "settings.support": ("Support", "الدعم"),
 "param.shutter": ("SHUTTER", "الغالق"),
 "param.iso": ("ISO", "ISO"),
 "param.wb": ("WB", "الأبيض"),
 "param.focus": ("FOCUS", "التركيز"),
 "param.ev": ("EV", "EV"),
 "theme.titanium": ("Titanium", "تيتانيوم"),
 "theme.brass": ("Brass", "نحاس"),
 "theme.black": ("Black", "أسود"),
 "look.natural": ("Natural", "طبيعي"),
 "look.natural.note": ("True colour, gentle film curve.", "ألوان صادقة بمنحنى فيلم هادئ."),
 "look.baghdad_dusk": ("Baghdad Dusk", "غسق بغداد"),
 "look.baghdad_dusk.note": ("Warm rose highlights over cool evening shadows.", "إضاءات وردية دافئة فوق ظلال مسائية باردة."),
 "look.desert_gold": ("Desert Gold", "ذهب الصحراء"),
 "look.desert_gold.note": ("Sun-baked gold, soft lifted shadows.", "ذهب محروق بالشمس وظلال مرفوعة بلطف."),
 "look.tigris_night": ("Tigris Night", "ليل دجلة"),
 "look.tigris_night.note": ("Deep river blues that keep the city lights warm.", "زرقة النهر العميقة مع دفء أضواء المدينة."),
 "look.silver60": ("60s Silver", "فضة الستينات"),
 "look.silver60.note": ("Black and white with a red-filter punch.", "أبيض وأسود بقوة الفلتر الأحمر."),
 "look.souq_brass": ("Souq Brass", "سوق الصفّافير"),
 "look.souq_brass.note": ("Coppersmith amber, rich contrast.", "كهرماني النحّاسين وتباين غني."),
 "look.palm_grove": ("Palm Grove", "بستان النخيل"),
 "look.palm_grove.note": ("Lush palm greens, soft warm light.", "خضرة النخيل الكثيفة وضوء دافئ ناعم."),
 "look.basra_haze": ("Basra Haze", "ضباب البصرة"),
 "look.basra_haze.note": ("Faded pastel, like a humid harbour morning.", "ألوان باهتة كصباح ميناء رطب."),
 "Lahza Camera": ("Lahza Camera", "كاميرا لحظة"),
 "Open Lahza": ("Open Lahza", "افتح لحظة"),
 "Opens the Lahza camera.": ("Opens the Lahza camera.", "يفتح كاميرا لحظة."),
 "Opens the Lahza camera, ready to shoot.": ("Opens the Lahza camera, ready to shoot.", "يفتح كاميرا لحظة جاهزة للتصوير."),
}

INFO = {
 "CFBundleDisplayName": ("Lahza", "لحظة"),
 "NSCameraUsageDescription": ("Lahza uses the camera to take photos and videos.", "تستخدم لحظة الكاميرا لالتقاط الصور والفيديو."),
 "NSMicrophoneUsageDescription": ("Lahza records sound only while you record video.", "تسجّل لحظة الصوت فقط أثناء تسجيل الفيديو."),
 "NSPhotoLibraryAddUsageDescription": ("Lahza saves the photos and videos you take to your library. It never reads your photos.", "تحفظ لحظة ما تلتقطه من صور وفيديو في مكتبتك، ولا تقرأ صورك أبداً."),
}

WIDGET = {
 "Lahza": ("Lahza", "لحظة"),
 "Lahza Camera": ("Lahza Camera", "كاميرا لحظة"),
 "Open Lahza from the Lock Screen or Control Center.": ("Open Lahza from the Lock Screen or Control Center.", "افتح لحظة من شاشة القفل أو مركز التحكم."),
 "Opens the Lahza camera, ready to shoot.": ("Opens the Lahza camera, ready to shoot.", "يفتح كاميرا لحظة جاهزة للتصوير."),
}

def esc(s):
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")

def write(path, table, idx):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        for k in sorted(table):
            f.write(f'"{esc(k)}" = "{esc(table[k][idx])}";\n')

root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "app")
for i, lang in enumerate(["en", "ar"]):
    write(os.path.join(root, "Shared", "Resources", f"{lang}.lproj", "Localizable.strings"), S, i)
    write(os.path.join(root, "Shared", "Resources", f"{lang}.lproj", "InfoPlist.strings"), INFO, i)
    write(os.path.join(root, "LahzaWidgets", f"{lang}.lproj", "Localizable.strings"), WIDGET, i)
print("strings ok", len(S))
