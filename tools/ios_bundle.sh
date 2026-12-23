#!/bin/zsh
# ios_bundle.sh [device id]
# Turns the iPad build (cmake --preset iphoneos), or with PLATFORM=tvos the
# Apple TV one (cmake --preset appletvos), into a signed Liberty Pro Max.app
# and, given a device id, installs it:
#   - the runtime's dylibs and SDL3 into Frameworks/;
#   - the icon through an asset catalog (ICONS/icon1024.png, tvOS: ICONS/tvos/);
#   - the provisioning profile (PROFILE) and entitlements, then the signature.
# The game's files are not in the bundle (15 GB): tools/ios_push_game.py
# copies them into the app's Documents/game over the cable.
# Machine settings come from the environment (or tools/local.env):
#   GTAIV_APPLE_BUILD  the root of the Apple builds (default out/apple):
#                      build-ios, prefix-ios, profiles/libertypromax.mobileprovision
#                      and the app made here (out/)
#   BUILD, PREFIX, OUT, PROFILE  any one of those, set apart
# The app's bundle identifier is the profile's (its App ID without the team).
#   SIGN_ID  the signing identity's SHA-1 (default: one in the profile)
#   ICONS    the icons (default out/icons)
set -e
here=${0:A:h:h}
device=$1
[[ -f $here/tools/local.env ]] && . $here/tools/local.env
w=${GTAIV_APPLE_BUILD:-$here/out/apple}
if [[ ${PLATFORM:-ios} == tvos ]]; then
  : ${BUILD:=$w/build-tvos} ${PREFIX:=$w/prefix-tvos} ${OUT:=$w/out-tvos}
  : ${PROFILE:=$w/profiles/libertypromax-tvos.mobileprovision}
  entitlements=$here/port/ios/LibertyProMax-tvOS.entitlements
else
  : ${BUILD:=$w/build-ios} ${PREFIX:=$w/prefix-ios} ${OUT:=$w/out}
  : ${PROFILE:=$w/profiles/libertypromax.mobileprovision}
  entitlements=$here/port/ios/LibertyProMax.entitlements
fi
: ${ICONS:=$here/out/icons}
# Signing is optional: SideStore applies the user's own signing at install.
if [[ -n ${PROFILE:-} && -f $PROFILE ]]; then
  if [[ -z ${SIGN_ID:-} ]]; then
    certs=$(security cms -D -i $PROFILE | python3 -I -c 'import plistlib,sys,hashlib
for c in plistlib.loads(sys.stdin.buffer.read())["DeveloperCertificates"]: print(hashlib.sha1(c).hexdigest().upper())')
    for id in $(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2}'); do
      if print -r -- $certs | grep -qx $id; then SIGN_ID=$id; break; fi
    done
  fi
  [[ -n $SIGN_ID ]] || { echo "no Apple Development signing identity; set SIGN_ID" >&2; exit 1; }
fi
[[ -d $BUILD/gtaiv.app ]] || { echo "build first: $BUILD/gtaiv.app" >&2; exit 1; }
app=$OUT/LibertyProMax.app
mkdir -p $OUT
rsync -a --delete --exclude Frameworks $BUILD/gtaiv.app/ $app/
mkdir -p $app/Frameworks
rsync -a --delete $BUILD/x86recomp/librecomp_*.dylib $PREFIX/lib/libSDL3.0.dylib $app/Frameworks/

vehicle_images=$here/Resources/VehicleImages
[[ -d $vehicle_images ]] || { echo "missing generated vehicle previews: $vehicle_images" >&2; exit 1; }
expected_vehicle_images=$(grep -c '    {"' $here/src/trainer_vehicles.h)
actual_vehicle_images=$(find $vehicle_images -maxdepth 1 -type f -name '*.png' | wc -l | tr -d ' ')
[[ $expected_vehicle_images -gt 0 && $actual_vehicle_images -eq $expected_vehicle_images ]] || {
  echo "vehicle preview count mismatch: expected $expected_vehicle_images, found $actual_vehicle_images" >&2
  exit 1
}
mkdir -p $app/VehicleImages
rsync -a --delete $vehicle_images/ $app/VehicleImages/
echo "Bundled $actual_vehicle_images original GTA IV vehicle previews."

if [[ ${PLATFORM:-ios} == tvos ]]; then
  [[ -f $ICONS/icon1024.png ]] && cp $ICONS/icon1024.png $app/LauncherLogo.png
else
  [[ -f $ICONS/icon1024.png ]] || { echo "missing iOS app icon: $ICONS/icon1024.png" >&2; exit 1; }
  cp $ICONS/icon1024.png $app/LauncherLogo.png
  # Render the source artwork into a real bundled PNG. UIImage imageNamed:
  # resolves this exact resource name at runtime; keeping SVG as source makes
  # the artwork reviewable while the IPA contains a native iOS image.
  background_svg="$here/Resources/LauncherBackground.svg"
  [[ -s "$background_svg" ]] || { echo "missing launcher background artwork: $background_svg" >&2; exit 1; }
  command -v rsvg-convert >/dev/null 2>&1 || { echo "rsvg-convert is required (install Homebrew librsvg)" >&2; exit 1; }
  rsvg-convert --width 2400 --height 1100 --output "$app/LauncherBackground.png" "$background_svg"
  [[ -s "$app/LauncherBackground.png" ]] || { echo "launcher background render failed" >&2; exit 1; }
  background_size="$(sips -g pixelWidth -g pixelHeight "$app/LauncherBackground.png")"
  echo "$background_size"
  echo "$background_size" | grep -q 'pixelWidth: 2400'
  echo "$background_size" | grep -q 'pixelHeight: 1100'
  asset_catalog=$OUT/AppIcon.xcassets
  icon_set=$asset_catalog/AppIcon.appiconset
  rm -rf $asset_catalog
  mkdir -p $icon_set
  cp $ICONS/icon1024.png $icon_set/AppIcon.png
  cat > $icon_set/Contents.json <<'JSON'
{
  "images" : [
    {
      "filename" : "AppIcon.png",
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
JSON
  partial_plist=$OUT/assetcatalog-generated-info.plist
  xcrun actool --output-format human-readable-text --notices --warnings \
    --platform iphoneos --minimum-deployment-target 17.0 \
    --app-icon AppIcon --output-partial-info-plist "$partial_plist" \
    --compile "$app" "$asset_catalog"
  python3 - "$app/Info.plist" "$partial_plist" <<'PY'
import plistlib, sys
from pathlib import Path
app_plist, partial_plist = map(Path, sys.argv[1:])
base = plistlib.loads(app_plist.read_bytes())
generated = plistlib.loads(partial_plist.read_bytes())
base.update(generated)
app_plist.write_bytes(plistlib.dumps(base, fmt=plistlib.FMT_XML, sort_keys=False))
PY
  # Remove legacy loose icon PNGs inherited from the game's original app bundle.
  # They can override the modern AppIcon asset catalog on iOS when CFBundleIconFiles
  # is present, which caused the Home Screen icon to remain the old artwork.
  rm -f "$app"/AppIcon*.png
  python3 - "$app/Info.plist" <<'PY'
import plistlib, sys
from pathlib import Path
p = Path(sys.argv[1])
info = plistlib.loads(p.read_bytes())
for key in ("CFBundleIcons", "CFBundleIcons~ipad"):
    icons = info.get(key)
    if isinstance(icons, dict):
        primary = icons.get("CFBundlePrimaryIcon")
        if isinstance(primary, dict):
            primary.pop("CFBundleIconFiles", None)
            primary["CFBundleIconName"] = "AppIcon"
            icons["CFBundlePrimaryIcon"] = primary
            info[key] = icons
info["CFBundleIconName"] = "AppIcon"
p.write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_XML, sort_keys=False))
PY
  test -s "$app/Assets.car"
  /usr/libexec/PlistBuddy -c 'Print :CFBundleIconName' "$app/Info.plist" >/dev/null
  if find "$app" -maxdepth 1 -name 'AppIcon*.png' -print -quit | grep -q .; then
    echo "legacy loose AppIcon PNGs remain in app bundle" >&2
    exit 1
  fi
  plutil -lint "$app/Info.plist"
fi

if [[ -n ${PROFILE:-} && -f $PROFILE ]]; then
  cp $PROFILE $app/embedded.mobileprovision
  ent=$OUT/entitlements.plist
  cp $entitlements $ent
  prof_ent=$OUT/profile-entitlements.plist
  security cms -D -i $PROFILE | plutil -extract Entitlements xml1 -o $prof_ent -
  appid=$(/usr/libexec/PlistBuddy -c "Print :application-identifier" $prof_ent)
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier ${appid#*.}" $app/Info.plist
  for k in application-identifier com.apple.developer.team-identifier; do
    v=$(/usr/libexec/PlistBuddy -c "Print :$k" $prof_ent)
    /usr/libexec/PlistBuddy -c "Delete :$k" $ent 2>/dev/null || true
    /usr/libexec/PlistBuddy -c "Add :$k string $v" $ent
  done
  for d in $app/Frameworks/*.dylib; do codesign --force --sign $SIGN_ID --timestamp=none $d; done
  codesign --force --sign $SIGN_ID --entitlements $ent --timestamp=none --generate-entitlement-der $app
  echo "developer-signed: $app"
else
  # Ad-hoc signing only; SideStore will re-sign on installation.
  for d in $app/Frameworks/*.dylib; do codesign --force --sign - --timestamp=none $d; done
  codesign --force --sign - --timestamp=none $app
  echo "ad-hoc app bundle prepared for SideStore: $app"
fi

if [[ -n $device ]]; then
  xcrun devicectl device install app --device $device $app
fi
