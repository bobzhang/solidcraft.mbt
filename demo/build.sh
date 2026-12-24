#!/bin/sh
# Build the demo's engine and put it beside the page. Then, to look at it:
#   python3 -m http.server -d demo/web 8000      and open http://localhost:8000
set -e
cd "$(dirname "$0")/.."
moon build demo/engine --target wasm-gc --release
cp "$(find _build/wasm-gc/release -path '*demo/engine/engine.wasm' | head -1)" demo/web/engine.wasm
ls -l demo/web/engine.wasm
