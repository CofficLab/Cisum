#!/bin/zsh
set -euo pipefail

cd "$(dirname "$0")"

CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
PROFILE="$(mktemp -d)"
trap 'rm -rf "$PROFILE"' EXIT

render() {
  local name="$1" lang="$2"
  mkdir -p "visionos-$lang"
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars \
    --user-data-dir="$PROFILE" --no-first-run --no-default-browser-check \
    --force-device-scale-factor=2 --window-size=1920,1080 \
    --virtual-time-budget=4000 \
    --screenshot="visionos-$lang/${name}.png" \
    "file://$PWD/../src/visionos/${name}.html?lang=$lang" 2>/dev/null
}

posters=(01-player 02-library 03-scenes 04-appearance)
langs=(hans hant ja en es de fr pt ko)

for lang in $langs; do
  for name in $posters; do
    render "$name" "$lang"
    echo "rendered visionos-$lang/${name}.png"
  done
done
