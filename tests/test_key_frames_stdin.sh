#!/usr/bin/env bash
# Regression test: ffmpeg inside the key-frame loop must not consume the loop's stdin.
#
# extract-frames.sh reads scene timestamps with `while read ... done < scene_changes.txt`.
# Without -nostdin, ffmpeg reads that same stdin, corrupting later timestamps; a bad
# timestamp then fails ffmpeg and `set -e` aborts before metadata.json is written.
#
# Override the script under test with EXTRACT_FRAMES=/path/to/extract-frames.sh.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="${EXTRACT_FRAMES:-$REPO_DIR/scripts/extract-frames.sh}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fail() { echo "  $*" >&2; exit 1; }

# Synthetic video: 8 solid-color segments of 0.4 s, so every cut is a scene change.
COLORS=(red blue green yellow white black cyan magenta)
INPUTS=()
for C in "${COLORS[@]}"; do
    INPUTS+=(-f lavfi -i "color=c=${C}:s=320x240:r=30:d=0.4")
done
ffmpeg -nostdin -loglevel error "${INPUTS[@]}" \
    -filter_complex "concat=n=${#COLORS[@]}:v=1:a=0" -pix_fmt yuv420p "$WORK/cuts.mp4"

# ffmpeg polls stdin for keypresses at most every 100 ms of wall time, so on a tiny
# video each key-frame call finishes before it ever reads stdin and the bug hides.
# This wrapper runs the real ffmpeg with -re (read input at native speed) for the
# key-frame calls only (identified by -update 1), so each one lasts long enough
# for the stdin poll to fire whenever -nostdin is missing.
# Verified on Linux. Native Windows ffmpeg may not read keypresses from a redirected
# file at all; there the bug cannot occur, and this test cannot detect its return.
REAL_FFMPEG="$(command -v ffmpeg)"
mkdir -p "$WORK/bin"
cat > "$WORK/bin/ffmpeg" <<WRAPPER
#!/usr/bin/env bash
for ARG in "\$@"; do
    [[ "\$ARG" == "-update" ]] && exec "$REAL_FFMPEG" -re "\$@"
done
exec "$REAL_FFMPEG" "\$@"
WRAPPER
chmod +x "$WORK/bin/ffmpeg"

OUT="$WORK/frames"
PATH="$WORK/bin:$PATH" bash "$SCRIPT" "$WORK/cuts.mp4" "$OUT" 1 0 0 4x4 > "$WORK/log.txt" 2>&1 \
    || fail "extract-frames.sh exited non-zero (see output below)"$'\n'"$(tail -5 "$WORK/log.txt")"

[[ -f "$OUT/metadata.json" ]] || fail "metadata.json was not written"
python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$OUT/metadata.json" \
    || fail "metadata.json is not valid JSON"

SCENES=$(wc -l < "$OUT/scene_changes.txt" | tr -d ' ')
[[ "$SCENES" -ge 5 ]] || fail "expected at least 5 scene changes, got $SCENES"

# Every detected timestamp (up to the 20 key-frame cap) must have a key frame with that exact timestamp.
IDX=0
while IFS= read -r TS; do
    IDX=$((IDX + 1))
    [[ "$IDX" -gt 20 ]] && break
    EXPECTED="$OUT/key_frames/scene_$(printf '%02d' "$IDX")_$(echo "$TS" | tr '.' '_')s.jpg"
    [[ -f "$EXPECTED" ]] || fail "missing key frame for ${TS}s: $(basename "$EXPECTED")"
done < "$OUT/scene_changes.txt"

KEYS=$(find "$OUT/key_frames" -name 'scene_*.jpg' | wc -l | tr -d ' ')
WANT=$(( SCENES < 20 ? SCENES : 20 ))
[[ "$KEYS" -eq "$WANT" ]] || fail "expected $WANT key frames, found $KEYS"
