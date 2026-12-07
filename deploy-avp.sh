#!/bin/zsh
# Build KendoFruit, install it on your Vision Pro, and launch it.
# Put your headset's ID in .device-id (not committed) or set DEVICE_ID.
# List IDs with: xcrun xctrace list devices
# Run from an SSH/terminal session where the login keychain is unlocked.
set -euo pipefail

readonly BUNDLE_ID="org.nvot.kendofruit"
readonly APP_PATH="build/Build/Products/Debug-xros/KendoFruit.app"

cd "$(dirname "$0")"

DEVICE_ID="${DEVICE_ID:-$(cat .device-id 2>/dev/null || true)}"
if [[ -z "${DEVICE_ID}" ]]; then
  echo "No headset ID. Put it in .device-id or set DEVICE_ID." >&2
  exit 1
fi

security unlock-keychain ~/Library/Keychains/login.keychain-db

echo "==> Building (headset must be on and unlocked)..."
xcodebuild -project KendoFruit.xcodeproj -scheme KendoFruit \
  -destination "id=${DEVICE_ID}" \
  -allowProvisioningUpdates -derivedDataPath build build -quiet

echo "==> Installing on the headset..."
xcrun devicectl device install app --device "${DEVICE_ID}" "${APP_PATH}"

echo "==> Launching..."
xcrun devicectl device process launch --device "${DEVICE_ID}" "${BUNDLE_ID}" \
  || echo "Launch failed; open KendoFruit from the Home View instead."

echo "==> Done."
