#!/usr/bin/env bash
# Build and launch Tandem, from a clean checkout.
#
# The provider panel is a WEB app; the iPhone app is the patient side.
#
#   ./demo.sh            patient side, already signed in
#   ./demo.sh signup     patient side, starting at the account screen
#   ./demo.sh web        serve the provider panel at http://localhost:8787
#   ./demo.sh provider   provider panel on the phone (fallback only)
set -euo pipefail
cd "$(dirname "$0")"

DEVICE="${TANDEM_DEVICE:-iPhone 17 Pro}"
BUNDLE="health.tandem.app"
PORT="${TANDEM_PORT:-8787}"
MODE="${1:-patient}"

case "$MODE" in
  patient)  ARG="-signedin" ;;
  signup)   ARG="-signout"  ;;
  provider) ARG="-provider" ;;
  detail)   ARG="-detail"   ;;
  web)      ARG="" ;;
  *) echo "usage: ./demo.sh [patient|signup|web|provider|detail]" >&2; exit 2 ;;
esac

say() { printf '\033[1m==>\033[0m %s\n' "$1"; }

# 1. The payload. Regenerated every run so the app can never show stale numbers.
if [ ! -f data/panel/panel.json ]; then
  say "Normalizing Synthea bundles (first run)"
  .venv/bin/tandem normalize data/raw/synthea_fhir
  # Synthea cannot produce poor glycemic control; this makes HbA1c demoable and
  # records what it changed in data/panel/adjustments.json, which the app shows.
  say "Applying the documented HbA1c adjustment"
  .venv/bin/python -I scripts/adjust_hba1c.py --year "$(date +%Y)"
fi
say "Building payload"
.venv/bin/tandem payload -o web/payload.json

if [ "$MODE" = provider ]; then
  exec .venv/bin/tandem serve
fi

mkdir -p ios/Tandem/Resources
cp web/payload.json ios/Tandem/Resources/payload.json

# The provider panel is a static page over the same payload; nothing to build.
if [ "$MODE" = "web" ]; then
  if [ ! -f web/index.html ]; then
    echo "web/index.html is not on this branch (see branch provider-web-reference)" >&2
    exit 1
  fi
  say "Serving the provider panel at http://localhost:$PORT"
  open "http://localhost:$PORT" 2>/dev/null || true
  exec python3 -m http.server "$PORT" --bind 127.0.0.1 --directory web
fi

# 2. The Xcode project is generated, not committed.
say "Generating Xcode project"
(cd ios && xcodegen generate)

say "Building app"
xcodebuild -project ios/Tandem.xcodeproj -scheme Tandem \
  -sdk iphonesimulator -destination "generic/platform=iOS Simulator" \
  -configuration Debug build -quiet

APP=$(xcodebuild -project ios/Tandem.xcodeproj -scheme Tandem \
  -sdk iphonesimulator -destination "generic/platform=iOS Simulator" \
  -configuration Debug -showBuildSettings 2>/dev/null \
  | awk -F' = ' '/ BUILT_PRODUCTS_DIR /{print $2}' | head -1)/Tandem.app
[ -d "$APP" ] || { echo "built app not found at $APP" >&2; exit 1; }

# 3. Boot, install, launch.
say "Booting $DEVICE"
xcrun simctl boot "$DEVICE" 2>/dev/null || true
open -a Simulator
for _ in $(seq 1 40); do
  xcrun simctl list devices | grep -q "$DEVICE (.*) (Booted)" && break
  /bin/sleep 1
done

xcrun simctl terminate "$DEVICE" "$BUNDLE" 2>/dev/null || true
say "Installing"
xcrun simctl install "$DEVICE" "$APP"
say "Launching ($MODE)"
xcrun simctl launch "$DEVICE" "$BUNDLE" >/dev/null
say "Running."
