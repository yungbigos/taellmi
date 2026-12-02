#!/usr/bin/env bash
# Step 1 of the space view (ADR 0017): the space studies on your own concepts, on this Mac only.
#   scripts/space-check.sh                     read tällmi's index, open the studies, delete everything on ctrl-c
#   scripts/space-check.sh --db FILE           read another copy of the database (e.g. the demo app's)
#   scripts/space-check.sh --min-thoughts 2    leave out concepts with fewer thoughts (for a very large archive)
#   scripts/space-check.sh --no-open           don't open the browser (print the address only)
# Writes no thought text: only concept names and kinds, each thought's date and the concepts it mentions,
# links and constellations, into a private temporary folder that is removed when the script ends. The page
# is served with no-store, so the browser keeps no copy. Prints an anonymous summary that is safe to share.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STUDIES="$ROOT/docs/research/2026-10-space-studies"
PORT=8766
OPEN=1
ARGS=()
for a in "$@"; do
  case "$a" in
    --no-open) OPEN=0 ;;
    -h|--help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) ARGS+=("$a") ;;
  esac
done

if lsof -nP -iTCP:"$PORT" -sTCP:LISTEN > /dev/null 2>&1; then
  echo "port $PORT is busy. Is another space check still running? Stop it with ctrl-c first." >&2
  exit 1
fi

DIR="$(mktemp -d -t taellmi-space)"
chmod 700 "$DIR"
trap 'rm -rf "$DIR"; echo "▸ removed the export ($DIR)"' EXIT

echo "▸ reading your concepts (macOS may ask whether Terminal may read tällmi's data)"
python3 -I "$STUDIES/export_real.py" --out "$DIR/data.json" ${ARGS[@]+"${ARGS[@]}"}
[[ -s "$DIR/data.json" ]] || exit 1
python3 -I "$STUDIES/assemble.py" --data "$DIR/data.json" --out "$DIR" > /dev/null

echo "▸ open http://127.0.0.1:$PORT/preview.html#v2 (only this Mac can reach it)"
echo "▸ ctrl-c stops it and deletes the export"
[[ $OPEN == 1 ]] && (sleep 1; open "http://127.0.0.1:$PORT/preview.html#v2") &
python3 -I "$STUDIES/serve_private.py" "$DIR" "$PORT"
