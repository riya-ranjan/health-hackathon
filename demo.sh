#!/usr/bin/env bash
# Build and launch Tandem on the iPhone simulator, from a clean checkout.
#
#   ./demo.sh            provider panel
#   ./demo.sh patient    patient side
#   ./demo.sh detail     straight to the demo patient
set -euo pipefail
cd "$(dirname "$0")"

DEVICE="${TANDEM_DEVICE:-iPhone 17 Pro}"
BUNDLE="health.tandem.app"
MODE="${1:-provider}"

case "$MODE" in
  provider) ARG="-provider" ;;
  patient)  ARG="-patient"  ;;
  detail)   ARG="-detail"   ;;
  *) echo "usage: ./demo.sh [provider|patient|detail]" >&2; exit 2 ;;
esac

say() { printf '\033[1m==>\033[0m %s\n' "$1"; }

# 1. The payload. Regenerated every run so the app can never show stale numbers.
if [ ! -f data/panel/panel.json ]; then
  say "Normalizing Synthea bundles (first run)"
  .venv/bin/tandem normalize data/raw/synthea_fhir
  # Synthea cannot produce poor glycemic control; this makes HbA1c demoable and
  # records what it changed in data/panel/adjustments.json, which the app shows.
  say "Applying the documented HbA1c adjustment"
  python3 -I scripts/adjust_hba1c.py --year "$(date +%Y)"
fi
say "Building payload"
.venv/bin/tandem payload -o web/payload.json
cp web/payload.json ios/Tandem/Resources/payload.json

# 2. The Xcode project is generated, not committed.
if [ ! -d ios/Tandem.xcodeproj ]; then
  say "Generating Xcode project"
  (cd ios && xcodegen generate)
fi

say "Building app"
xcodebuild -project ios/Tandem.xcodeproj -scheme Tandem \
  -sdk iphonesimulator -destination "platform=iOS Simulator,name=$DEVICE" \
  -configuration Debug build -quiet

APP=$(xcodebuild -project ios/Tandem.xcodeproj -scheme Tandem \
  -sdk iphonesimulator -configuration Debug -showBuildSettings 2>/dev/null \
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
xcrun simctl launch "$DEVICE" "$BUNDLE" "$ARG" >/dev/null
say "Running."
