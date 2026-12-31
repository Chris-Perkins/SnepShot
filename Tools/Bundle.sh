set -eu

app=$1
shift
contents="$app/Contents"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

plutil -lint Resources/Info.plist Resources/SnepShot.entitlements
mkdir -p "$contents/MacOS" "$contents/Resources"
cp Resources/Info.plist "$contents/Info.plist"
cp .build/Snap.icns "$contents/Resources/Snap.icns"

for arch in "$@"; do
    swiftc -swift-version "$SWIFT_VERSION" -target "$arch-apple-macos$MACOSX_DEPLOYMENT_TARGET" -O -whole-module-optimization \
        Sources/*/*.swift -o "$work/SnepShot-$arch"
done

lipo -create "$work"/SnepShot-* -output "$contents/MacOS/SnepShot"
for arch in "$@"; do
    lipo "$contents/MacOS/SnepShot" -verify_arch "$arch"
done
