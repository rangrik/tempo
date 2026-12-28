#!/bin/zsh
# Makes build/Tempo-<version>.zip: signed, notarized by Apple, and ready to attach to a GitHub release.
# Once, before the first run: xcrun notarytool store-credentials tempo-notary
set -euo pipefail
cd "${0:a:h}/.."

: ${TEMPO_SIGN_IDENTITY:?Set it to your "Developer ID Application: ..." certificate}
profile=${TEMPO_NOTARY_PROFILE:-tempo-notary}
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Scripts/Info.plist)
zip=build/Tempo-$version.zip

Scripts/build-app.sh
# Without the files' extra attributes: plain `unzip` would leave them in the app as "._" files, and its seal would break.
pack=(ditto -c -k --keepParent --norsrc --noextattr build/Tempo.app $zip)
# Apple takes a zip. Its answer is then fixed to the app itself, so the zip is made a second time.
$pack
xcrun notarytool submit $zip --keychain-profile $profile --wait
xcrun stapler staple build/Tempo.app
$pack
# Fails here if a Mac that downloads it would refuse to open it, whichever way the zip is opened.
for unpack in "unzip -q $zip -d" "ditto -x -k $zip"; do
    folder=$(mktemp -d)
    ${=unpack} $folder
    codesign --verify --deep --strict $folder/Tempo.app
    xcrun stapler validate -q $folder/Tempo.app
    spctl --assess --type execute -vv $folder/Tempo.app
    rm -rf $folder
done
shasum -a 256 $zip
