#!/bin/sh
# Build a signed, notarized, stapled QuietJump.dmg for distribution.
#
# This is NOT the script for working on the app; that is install.sh, which signs with the same Developer ID
# identity this script does, so that the Accessibility grant survives rebuilds and survives swapping an
# everyday build for a release. What that build does not get is notarization, and signing alone is not
# enough for a copy someone downloads: it carries the quarantine bit, and Gatekeeper refuses anything
# quarantined that is not signed by a Developer ID identity AND notarized by Apple. The user does not get a
# "this is unsigned" warning they can click past, they get "QuietJump is damaged and can't be opened",
# which is Gatekeeper's wording for a signature it will not evaluate.
#
# Prerequisites, both one-off:
#
#   1. A "Developer ID Application" certificate from an Apple Developer Program membership, in the login
#      keychain. `security find-identity -v -p codesigning` must list it.
#   2. A notarytool credential profile:
#
#        xcrun notarytool store-credentials quietjump-notary \
#          --apple-id you@example.com --team-id XXXXXXXXXX --password <app-specific-password>
#
#      The app-specific password comes from appleid.apple.com, not your Apple account password.
#
# Then: ./release.sh
#
# Expect two notarization round trips and roughly five minutes. The app is notarized and stapled before the
# disk image is built around it, because an image is a snapshot and a ticket stapled after the fact never
# reaches the copy inside. See the note above the first round trip.

set -e
cd "$(dirname "$0")"

IDENTITY="${SIGNING_IDENTITY:-Developer ID Application}"
PROFILE="${NOTARY_PROFILE:-quietjump-notary}"
STAGE="build/dmg"
DMG="build/QuietJump.dmg"

if ! security find-identity -v -p codesigning | grep -q "Developer ID Application"; then
    echo "error: no Developer ID Application identity in the keychain." >&2
    echo "       Notarization cannot proceed without one; see the notes at the top of this script." >&2
    exit 1
fi

# Manual signing still wants a team, even with the identity named outright: without it xcodebuild stops
# with "Signing for QuietJump requires selecting either a development team or a provisioning profile".
# The team is read off the certificate rather than committed to the project, so the repository does not
# carry one person's team ID and anyone with their own Developer ID can run this unchanged.
TEAM_ID="${DEVELOPMENT_TEAM:-$(security find-identity -v -p codesigning \
    | sed -n 's/.*"Developer ID Application: .*(\([A-Z0-9]*\))".*/\1/p' | head -1)}"

if [ -z "$TEAM_ID" ]; then
    echo "error: found a Developer ID identity but could not read a team ID out of it." >&2
    echo "       Set DEVELOPMENT_TEAM=XXXXXXXXXX and run again." >&2
    exit 1
fi

echo "==> building Release, hardened runtime on, signed as: $IDENTITY ($TEAM_ID)"
# Hardened runtime is not optional: notarization rejects anything built without it. The base entitlements
# are suppressed because Xcode injects get-task-allow into an ordinary build, which lets any process attach
# a debugger to the shipped app and is itself grounds for rejection.
xcodebuild -project QuietJump.xcodeproj -scheme QuietJump -configuration Release \
    -derivedDataPath ./build build -quiet \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="$IDENTITY" \
    DEVELOPMENT_TEAM="$TEAM_ID" \
    ENABLE_HARDENED_RUNTIME=YES \
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
    OTHER_CODE_SIGN_FLAGS="--timestamp"

APP="build/Build/Products/Release/QuietJump.app"

echo "==> verifying the signature before spending a notarization round trip on it"
codesign --verify --strict --deep --verbose=2 "$APP"
# Fails if the timestamp or the hardened runtime is missing, which is the whole reason to check here: the
# notary service reports both, but twenty minutes later.
codesign -d --verbose=4 "$APP" 2>&1 | grep -q "flags=.*runtime" \
    || { echo "error: hardened runtime flag is not set on the built app" >&2; exit 1; }

# Two notarization round trips, and the order is the entire point.
#
# A ticket can only be stapled after the notary service has accepted the thing it belongs to, and a disk
# image is a snapshot: whatever the app looked like when hdiutil ran is what a user drags to /Applications
# forever after. Notarizing the image alone therefore staples the image and leaves the app inside it
# without a ticket, so an offline Mac has nothing local to check and refuses to open it. The app has to be
# notarized and stapled *first*, and only then sealed into an image which is itself notarized and stapled.

echo "==> notarizing the app (round trip 1 of 2, this takes a few minutes)"
# The notary service does not accept a bundle directly, only an archive of one. ditto with these flags is
# what Apple documents for the job: plain zip mangles symlinks and extended attributes inside the bundle
# and the submission comes back invalid.
ZIP="build/QuietJump.zip"
rm -f "$ZIP"
/usr/bin/ditto -c -k --keepParent --sequesterRsrc "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
rm -f "$ZIP"

echo "==> stapling the app, before it is sealed into the image"
xcrun stapler staple "$APP"

echo "==> building the disk image around the stapled app"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname QuietJump -srcfolder "$STAGE" -ov -format UDZO "$DMG" -quiet
codesign --sign "$IDENTITY" --timestamp "$DMG"

echo "==> notarizing the image (round trip 2 of 2)"
# The image needs its own ticket: Gatekeeper assesses the .dmg the user downloaded, as its own quarantined
# object, before anything inside it is ever reached.
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait

echo "==> stapling the image"
xcrun stapler staple "$DMG"

echo "==> what Gatekeeper makes of it"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
spctl --assess --type execute --verbose=2 "$APP"

# The check that actually matters, and the one whose absence shipped an unstapled app once already: the
# copy inside the image is what a user ends up running, and it needs its own ticket to open on a Mac that
# cannot reach Apple. spctl above passes either way when this machine is online, so it cannot catch this.
echo "==> confirming the app inside the image carries its own ticket"
MOUNT=$(hdiutil attach "$DMG" -nobrowse -readonly | grep -o '/Volumes/.*' | head -1)
if ! xcrun stapler validate "$MOUNT/QuietJump.app" >/dev/null 2>&1; then
    hdiutil detach "$MOUNT" -quiet
    echo "error: the app inside the image has no stapled ticket." >&2
    echo "       It would fail to open on a Mac that is offline. Do not ship this image." >&2
    exit 1
fi
hdiutil detach "$MOUNT" -quiet
echo "    stapled, so it opens offline too"

rm -rf "$STAGE"
# The loose bundle in build/ has done its job: the copy a user gets is the one sealed inside the image.
# Left behind, it is a second copy at a second path, launchable by accident and earning its own separate
# (and separately confusing) Accessibility entry, which is why install.sh deletes its copy too. Under
# set -e this line is only reached when every step above succeeded, and that is the right guard: after a
# failure the bundle is the thing to point codesign -d and stapler validate at, so it stays.
rm -rf "$APP"
echo
echo "Done: $DMG"
echo "Test it the way a user will: download it over the network, or run"
echo "  xattr -w com.apple.quarantine '0081;00000000;Safari;' $DMG"
echo "on a copy first. A DMG that has never been quarantined tells you nothing."
