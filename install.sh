#!/bin/sh
# Build, install to /Applications, and relaunch.
#
# The app is signed with the same Developer ID identity release.sh uses. macOS ties an Accessibility grant
# to the app's designated requirement, and a Developer ID signature pins the CERTIFICATE rather than the
# code hash, so rebuilds keep satisfying it and the grant survives them: no re-granting, and no tccutil
# reset here.
#
# Matching release.sh matters as much as the pinning does. The requirement is the thing TCC stores, so a
# development build and a release build signed by different certificates are two different apps as far as
# the grant is concerned, and installing one silently orphans the permission given to the other. The
# symptom is the misleading one: System Settings goes on showing the toggle ON while the app that is
# actually running says it has no permission.
#
# Still install through this script rather than running the copy in build/. macOS records the grant per
# path as well as per signature, so a second copy at a second path earns its own separate entry in the
# Accessibility list, and you end up toggling one while the other runs.

set -e
cd "$(dirname "$0")"

IDENTITY="${SIGNING_IDENTITY:-Developer ID Application}"
TEAM_ID="${DEVELOPMENT_TEAM:-}"

# Only the default path insists on a Developer ID. An explicit SIGNING_IDENTITY is someone saying they know
# what they are giving up, so it is left alone: the checks below would otherwise stop a machine that has no
# such certificate from building at all.
if [ "$IDENTITY" = "Developer ID Application" ]; then
    if ! security find-identity -v -p codesigning | grep -q "Developer ID Application"; then
        echo "error: no Developer ID Application identity in the keychain." >&2
        echo "       The Accessibility grant is filed against one, so building without it would install" >&2
        echo "       an app macOS refuses to trust. See Signing in DEVELOPING.md, or build anyway with" >&2
        echo "       SIGNING_IDENTITY=\"-\" ./install.sh and re-grant after every build." >&2
        exit 1
    fi

    # Manual signing still wants a team, even with the identity named outright: without it xcodebuild stops
    # with "Signing for QuietJump requires selecting either a development team or a provisioning profile".
    # Read off the certificate rather than committed to the project, exactly as release.sh does it, so the
    # repository does not carry one person's team ID.
    if [ -z "$TEAM_ID" ]; then
        TEAM_ID=$(security find-identity -v -p codesigning \
            | sed -n 's/.*"Developer ID Application: .*(\([A-Z0-9]*\))".*/\1/p' | head -1)
    fi

    if [ -z "$TEAM_ID" ]; then
        echo "error: found a Developer ID identity but could not read a team ID out of it." >&2
        echo "       Set DEVELOPMENT_TEAM=XXXXXXXXXX and run again." >&2
        exit 1
    fi
fi

echo "==> building, signed as: $IDENTITY${TEAM_ID:+ ($TEAM_ID)}"
# Hardened runtime stays off here, unlike in release.sh. Notarization is the only thing that requires it,
# and it is no part of the designated requirement, so leaving it off costs the grant nothing.
xcodebuild -project QuietJump.xcodeproj -scheme QuietJump -configuration Release \
    -derivedDataPath ./build build -quiet \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="$IDENTITY" \
    ${TEAM_ID:+DEVELOPMENT_TEAM="$TEAM_ID"}

echo "==> quitting any running copy"
pkill -f "QuietJump.app/Contents/MacOS/QuietJump" 2>/dev/null || true
sleep 1

echo "==> installing to /Applications"
rm -rf /Applications/QuietJump.app
cp -R build/Build/Products/Release/QuietJump.app /Applications/
# Leaving this behind would let you launch a second copy from a second path, which earns its own separate
# (and separately confusing) Accessibility entry.
rm -rf build/Build/Products/Release/QuietJump.app

echo "==> launching"
open -a /Applications/QuietJump.app

echo
if [ "$IDENTITY" = "Developer ID Application" ]; then
    echo "Done. The Accessibility grant carries over between builds, and between these builds and a release."
else
    echo "Done. Signed as $IDENTITY, which pins the code hash rather than a certificate, so this build does"
    echo "NOT satisfy an existing Accessibility grant. Expect to grant the permission again."
fi
echo "The menu bar icon tells you whether it is in place."
