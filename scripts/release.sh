#!/bin/sh
# Builds both release artifacts from one archive. docs/release.md lists every step around it.
#   archive              archive Release from a clean tree
#   appstore [--local]   export for App Store Connect and upload, or with --local only write the .pkg
#   dmg                  export with Developer ID, then build, sign, notarize and staple the DMG
set -eu

cd -- "$(dirname "$0")/.."
team=7FWQ39S7DF
out=build.noindex/release
archive=$out/BrushesQuickLook.xcarchive
bql=.claude/skills/verify-brushes-quicklook/bql
notary_profile=${NOTARY_PROFILE:-brushes-quicklook-notary}

fail() {
    echo "release.sh: $*" >&2
    exit 1
}

need_archive() {
    [ -d "$archive" ] || fail "no archive at $archive. Run scripts/release.sh archive first."
}

case "${1-}" in
archive)
    [ -z "$(git status --porcelain)" ] || fail "the tree has uncommitted changes. Commit them so the archive matches a commit."
    xcodegen generate
    rm -rf "$archive"
    xcodebuild -project BrushesQuickLook.xcodeproj -scheme BrushesQuickLook -configuration Release \
        -archivePath "$archive" -allowProvisioningUpdates -quiet \
        CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development" DEVELOPMENT_TEAM=$team \
        CURRENT_PROJECT_VERSION="$(git rev-list --count HEAD)" archive
    "$bql" check-build "$archive/Products/Applications/BrushesQuickLook.app"
    ;;
appstore)
    need_archive
    # The local export is what gets checked. An upload exports the same archive again with destination upload.
    rm -rf "$out/appstore"
    mkdir -p "$out/appstore"
    plutil -replace destination -string export -o "$out/appstore/ExportOptions.plist" scripts/ExportOptions-AppStore.plist
    xcodebuild -exportArchive -archivePath "$archive" -exportPath "$out/appstore" \
        -exportOptionsPlist "$out/appstore/ExportOptions.plist" -allowProvisioningUpdates
    pkgutil --check-signature "$out/appstore/BrushesQuickLook.pkg"
    pkgutil --expand-full "$out/appstore/BrushesQuickLook.pkg" "$out/appstore/expanded"
    "$bql" check-build "$out/appstore/expanded/Payload/BrushesQuickLook.app"
    [ "${2-}" = --local ] && exit 0
    xcodebuild -exportArchive -archivePath "$archive" -exportPath "$out/appstore/upload" \
        -exportOptionsPlist scripts/ExportOptions-AppStore.plist -allowProvisioningUpdates
    ;;
dmg)
    need_archive
    rm -rf "$out/developer-id" "$out/dmg"
    xcodebuild -exportArchive -archivePath "$archive" -exportPath "$out/developer-id" \
        -exportOptionsPlist scripts/ExportOptions.plist
    app=$out/developer-id/BrushesQuickLook.app
    "$bql" check-build "$app"
    version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
    dmg=$out/BrushesQuickLook-$version.dmg
    mkdir -p "$out/dmg"
    ditto "$app" "$out/dmg/BrushesQuickLook.app"
    ln -s /Applications "$out/dmg/Applications"
    hdiutil create -volname "Brushes Quick Look" -srcfolder "$out/dmg" -format UDZO -ov "$dmg"
    codesign --sign "Developer ID Application: Pawel Wozniak ($team)" --timestamp "$dmg"
    echo "Submitting $dmg for notarization with keychain profile $notary_profile. This waits for the result."
    xcrun notarytool submit "$dmg" --keychain-profile "$notary_profile" --wait --output-format json >"$out/notary.json" ||
        fail "notarytool submit failed: $(cat "$out/notary.json"). docs/release.md shows how to create the keychain profile."
    status=$(plutil -extract status raw "$out/notary.json")
    [ "$status" = Accepted ] ||
        fail "notarization ended with status $status. Run: xcrun notarytool log $(plutil -extract id raw "$out/notary.json") --keychain-profile $notary_profile"
    xcrun stapler staple "$dmg"
    spctl -a -t open --context context:primary-signature -v "$dmg"
    xcrun stapler validate "$dmg"
    echo "Ready to publish: $dmg"
    ;;
*)
    echo "usage: scripts/release.sh archive | appstore [--local] | dmg" >&2
    exit 2
    ;;
esac
