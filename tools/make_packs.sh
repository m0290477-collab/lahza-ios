#!/bin/bash
# Build 15: per-theme sound packs, derived from Lahza's own synthesized sounds (tools/make_assets.py) with ffmpeg
# filters. Original material, no third-party samples. Output: app/Shared/Resources/Sounds/<pack>__<name>.wav
cd "$(dirname "$0")/../app/Shared/Resources/Sounds"
declare -A F
F[luxury]="asetrate=48000*0.84,aresample=48000,lowpass=f=8500,aecho=0.8:0.6:70|140:0.22|0.12,volume=1.1"
F[funny]="asetrate=48000*1.38,aresample=48000,vibrato=f=9:d=0.25,volume=1.0"
F[rage]="asetrate=48000*0.74,aresample=48000,acrusher=bits=6:mix=0.45:mode=log,highpass=f=70,volume=1.25"
F[love]="asetrate=48000*1.12,aresample=48000,lowpass=f=6000,aecho=0.7:0.55:160|260:0.28|0.16,volume=0.95"
for p in luxury funny rage love; do
  for w in $(ls *.wav | grep -v "__"); do
    ffmpeg -y -loglevel error -i "$w" -af "${F[$p]},alimiter=limit=0.95" -ar 48000 -ac 1 -c:a pcm_s16le "${p}__${w}"
  done
done
ls | grep -c "__"
