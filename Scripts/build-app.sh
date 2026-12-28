#!/bin/zsh
# Builds build/Tempo.app from this checkout. Set TEMPO_SIGN_IDENTITY to sign with a certificate.
set -euo pipefail
cd "${0:a:h}/.."
unset SDKROOT

# Its own folder, so it can run beside `swift test`.
build=(swift build -c release --scratch-path .build/app)
$build
products=$($build --show-bin-path)
app=build/Tempo.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp "$products/Tempo" "$app/Contents/MacOS/Tempo"
cp "$products/tempo-emit" "$app/Contents/Helpers/tempo-emit"
cp Sources/TempoUI/Resources/* Scripts/Tempo.icns "$app/Contents/Resources/"
cp Scripts/Info.plist "$app/Contents/Info.plist"

sign=(codesign --force --options runtime --sign "${TEMPO_SIGN_IDENTITY:--}")
$sign "$app/Contents/Helpers/tempo-emit"
$sign "$app"
echo "$PWD/$app"
