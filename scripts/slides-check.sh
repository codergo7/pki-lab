#!/usr/bin/env bash
# Phase 8: check the deck. Starts the Slidev dev server on a free port, screenshots every slide at
# every click with Playwright, and reports content that leaves the slide and console errors.
# Screenshots: build/slides-shots/sNN-cKK.png. LAST=1 checks only the final click of each slide;
# SLIDES=4-12 checks only those slides. The full deck takes about 15 minutes.
set -uo pipefail
cd "$(dirname "$0")/../presentation/slidev"
PORT="${PORT:-3031}"
OUT="$(cd ../.. && pwd)/build/slides-shots"
rm -rf "$OUT"; mkdir -p "$OUT"
npx slidev --port "$PORT" >/dev/null 2>&1 &
SERVER=$!
trap 'kill $SERVER 2>/dev/null' EXIT
for _ in $(seq 1 60); do curl -s -o /dev/null "http://localhost:$PORT/1" && break; sleep 1; done
args=("http://localhost:$PORT" "$OUT"); [[ "${LAST:-0}" == 1 ]] && args+=(--last); [[ -n "${SLIDES:-}" ]] && args+=("--slides=$SLIDES")
node check-slides.mjs "${args[@]}"
