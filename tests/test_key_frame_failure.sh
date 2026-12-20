#!/usr/bin/env bash
# Regression test: a failed key-frame extraction must not abort the run.
#
# When every key frame fails, the key_frames/ directory is empty. Counting it with
# an `ls` glob exits non-zero under `set -euo pipefail` and aborted the script
# before metadata.json was written.
#
# Override the script under test with EXTRACT_FRAMES=/path/to/extract-frames.sh.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="${EXTRACT_FRAMES:-$REPO_DIR/scripts/extract-frames.sh}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fail() { echo "  $*" >&2; exit 1; }

# Synthetic video with scene changes, so the key-frame loop runs.
INPUTS=()
for C in red blue green; do
    INPUTS+=(-f lavfi -i "color=c=${C}:s=320x240:r=30:d=0.4")
done
ffmpeg -nostdin -loglevel error "${INPUTS[@]}" \
    -filter_complex "concat=n=3:v=1:a=0" -pix_fmt yuv420p "$WORK/cuts.mp4"

# Wrapper that makes every key-frame call (identified by -update 1) fail.
REAL_FFMPEG="$(command -v ffmpeg)"
mkdir -p "$WORK/bin"
cat > "$WORK/bin/ffmpeg" <<WRAPPER
#!/usr/bin/env bash
for ARG in "\$@"; do
    [[ "\$ARG" == "-update" ]] && exit 1
done
exec "$REAL_FFMPEG" "\$@"
WRAPPER
chmod +x "$WORK/bin/ffmpeg"

OUT="$WORK/frames"
PATH="$WORK/bin:$PATH" bash "$SCRIPT" "$WORK/cuts.mp4" "$OUT" 1 0 0 4x4 > "$WORK/log.txt" 2>&1 \
    || fail "extract-frames.sh exited non-zero (see output below)"$'\n'"$(tail -5 "$WORK/log.txt")"

[[ -s "$OUT/scene_changes.txt" ]] || fail "expected scene changes, so the key-frame loop runs"
grep -q "WARNING: key frame extraction failed" "$WORK/log.txt" || fail "expected a key-frame failure warning"
grep -q "Extracted: 0 key frames" "$WORK/log.txt" || fail "expected 'Extracted: 0 key frames'"
[[ -f "$OUT/metadata.json" ]] || fail "metadata.json was not written"
python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$OUT/metadata.json" \
    || fail "metadata.json is not valid JSON"
