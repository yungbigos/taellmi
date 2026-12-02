#!/usr/bin/env bash
# Speaks every invented sentence in sentences.tsv with macOS's German voice Anna, as 16 kHz mono WAV.
#   make-clips.sh <out-dir>
# Only Anna: the other German system voices are so unclear that Parakeet switches to English.
set -euo pipefail
OUT="${1:?usage: make-clips.sh <out-dir>}"
mkdir -p "$OUT"
while IFS=$'\t' read -r id rate text; do
  say -v Anna -r "$rate" -o "$OUT/$id.aiff" "$text"
  afconvert -f WAVE -d LEI16@16000 -c 1 "$OUT/$id.aiff" "$OUT/$id.wav"
  rm "$OUT/$id.aiff"
done <"$(dirname "$0")/sentences.tsv"
