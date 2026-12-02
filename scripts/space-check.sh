#!/usr/bin/env bash
# Step 1 of the space view (ADR 0017): the space studies on your own concepts, on this Mac only.
#   scripts/space-check.sh            read tällmi's index, open the studies, delete everything on ctrl-c
#   scripts/space-check.sh --db FILE  read another copy of the database (e.g. the demo app's)
#   scripts/space-check.sh --no-open  don't open the browser (print the address only)
# Writes no thought text: only concept names and kinds, dates, links and constellations, into a private
# temporary folder that is removed when the script ends. Prints an anonymous summary that is safe to share.
set -euo pipefail
cd "$(dirname "$0")/.."
STUDIES="docs/research/2026-10-space-studies"
PORT=8766
OPEN=1
ARGS=()
for a in "$@"; do if [[ "$a" == "--no-open" ]]; then OPEN=0; else ARGS+=("$a"); fi; done

DIR="$(mktemp -d -t taellmi-space)"
chmod 700 "$DIR"
trap 'rm -rf "$DIR"; echo "▸ removed the export ($DIR)"' EXIT

echo "▸ reading your concepts (macOS may ask whether Terminal may read tällmi's data)"
python3 -I "$STUDIES/export_real.py" --out "$DIR/data.json" ${ARGS[@]+"${ARGS[@]}"}
python3 -I "$STUDIES/assemble.py" --data "$DIR/data.json" --out "$DIR" > /dev/null

echo "▸ open http://127.0.0.1:$PORT/preview.html#v2 (only this Mac can reach it)"
echo "▸ ctrl-c stops it and deletes the export"
[[ $OPEN == 1 ]] && (sleep 1; open "http://127.0.0.1:$PORT/preview.html#v2") &
python3 -m http.server "$PORT" --bind 127.0.0.1 --directory "$DIR" 2> /dev/null
