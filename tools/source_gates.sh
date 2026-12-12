#!/bin/bash
# R1 source gates (SPEC §10): NoLegacySymbolsTest + NoArabicTest + no "iPhone" in new UI strings. Exit 1 on any hit.
cd "$(dirname "$0")/../app2" || exit 1
fail=0
legacy=$(grep -rnE '\b(Clay|Warm|RealSkin|STint|Camera3D|IntroRenderer|MoodDecor|MachinedDeck|DeckPuck|ThemeStore|CameraTheme|AppModel)\b' --include=*.swift Lahza LahzaUITests LahzaTests LahzaCapture LahzaWidgets | grep -v '"Warm"' )
if [ -n "$legacy" ]; then echo "LEGACY SYMBOLS:"; echo "$legacy"; fail=1; fi
arabic=$(grep -rlP '[\x{0600}-\x{06FF}]' --include=*.swift --include=*.strings --include=*.json --include=*.plist . )
if [ -n "$arabic" ]; then echo "ARABIC TEXT IN:"; echo "$arabic"; fail=1; fi
iphone=$(grep -rn '"[^"]*iPhone[^"]*"' --include=*.swift Lahza/Camera Lahza/Screens Lahza/World Lahza/App)
if [ -n "$iphone" ]; then echo "'iPhone' IN NEW STRINGS:"; echo "$iphone"; fail=1; fi
[ $fail = 0 ] && echo "source gates ok"
exit $fail
