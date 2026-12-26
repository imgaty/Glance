#!/bin/zsh
# Builds Glance.app into ./build.
#   --pull     first brings in what's new on this branch on GitHub (Rebuild uses it)
#   --run      relaunches it afterwards, with the welcome tour
#   --reset    with --run, erases all Glance keeps first: settings, tray, caches and permissions, so
#              it opens as if it had never been on this Mac (Rebuild uses it)
#   --release  builds what ships, optimized as one whole module, and leaves out where it was built
#              from (so no Rebuild menu item), for release.sh
set -euo pipefail
cd "$(dirname "$0")"

PULL=false RUN=false RESET=false RELEASE=false
for arg in "$@"; do
    case "$arg" in
        --pull) PULL=true ;;
        --run) RUN=true ;;
        --reset) RESET=true ;;
        --release) RELEASE=true ;;
        *) echo "Unknown option: $arg" >&2; exit 64 ;;
    esac
done

if $PULL; then
    # Only a fast-forward: if this copy and GitHub have each gone their own way, the build stops
    # rather than merging them here. Never waits for a password.
    GIT_TERMINAL_PROMPT=0 git pull --ff-only
fi

if $RELEASE; then
    # What ships: optimized as one whole module, which compiles all of Glance again each time.
    swift build -c release
    PRODUCTS=.build/release
else
    # Just as optimized (-O), but file by file and incremental, so a build after a small change
    # recompiles only the files it touches: seconds instead of a minute and a half. In a folder of
    # its own, so it and the tests' build in .build don't keep undoing each other.
    swift build -c debug -Xswiftc -O --scratch-path .build/app
    PRODUCTS=.build/app/debug
fi

APP=build/Glance.app
PLIST="$APP/Contents/Info.plist"
FRAMEWORKS="$APP/Contents/Frameworks"
SHARE="$APP/Contents/PlugIns/GlanceShare.appex"
LIVE="$APP/Contents/PlugIns/GlanceLive.appex"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$FRAMEWORKS" "$SHARE/Contents/MacOS" "$LIVE/Contents/MacOS" "$LIVE/Contents/Resources"
cp "$PRODUCTS/Glance" "$APP/Contents/MacOS/Glance"
# Optional power control, registered only after the user chooses to enable it.
mkdir -p "$APP/Contents/Library/HelperTools" "$APP/Contents/Library/LaunchDaemons"
cp "$PRODUCTS/GlancePowerHelper" "$APP/Contents/Library/HelperTools/"
cp Resources/dev.vibe.Glance.PowerControl.plist "$APP/Contents/Library/LaunchDaemons/"
# The Now Playing helper, which the app loads into /usr/bin/perl.
cp "$PRODUCTS/libGlanceNowPlaying.dylib" "$FRAMEWORKS/"
# What runs Apple's own code for the tour's menu bar pills (see Sources/GlancePills): a program for the Mac's own apps, and
# one for those that are the iPad's too. They're built as Apple's programs are, for arm64e, which the package manager can't
# do, and only when they change.
build_pills() {
    local out=$1 side=$2 from=Sources/GlancePills sdk=$(xcrun --show-sdk-path) target flags
    if [[ $side == Mac ]]; then
        target=arm64e-apple-macos27.3 flags=(-I $from/Apple -F $from/Apple)
        for framework in $from/Apple/*.framework; do flags+=(-Xlinker -weak_framework -Xlinker ${framework:t:r}); done
    else
        target=arm64e-apple-ios27.3-macabi
        flags=(-Fsystem $sdk/System/iOSSupport/System/Library/Frameworks -I $sdk/System/iOSSupport/usr/lib/swift)
    fi
    xcrun clang -target $target -isysroot $sdk -O2 -c $from/Support.c -o "$out.o"
    xcrun swiftc -swift-version 5 -module-name GlancePills -target $target -sdk $sdk -import-objc-header $from/Support.h \
        $flags $from/*.swift $from/$side/*.swift "$out.o" -o "$out"
    rm "$out.o"
}
PILLS=${PRODUCTS:h}/GlancePills
PILLS_SOURCES=$({
    functions build_pills
    xcrun --show-sdk-build-version
    find Sources/GlancePills -type f -print0 | sort -z | xargs -0 shasum
} | shasum)
if [[ ! -x "$PILLS" || ! -x "${PILLS}Catalyst" || "$(cat "$PILLS.sources" 2>/dev/null)" != "$PILLS_SOURCES" ]]; then
    build_pills "$PILLS" Mac &
    build_pills "${PILLS}Catalyst" Catalyst
    wait $!
    print -r -- "$PILLS_SOURCES" >"$PILLS.sources"
fi
mkdir -p "$APP/Contents/Helpers"
cp "$PILLS" "${PILLS}Catalyst" "$APP/Contents/Helpers/"
# Sparkle, for Check for Updates…. Glance isn't sandboxed, so it needs none of Sparkle's XPC services.
ditto "$PRODUCTS/Sparkle.framework" "$FRAMEWORKS/Sparkle.framework"
rm -rf "$FRAMEWORKS/Sparkle.framework/Versions/B/XPCServices" "$FRAMEWORKS/Sparkle.framework/XPCServices"
install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/Glance"
if ! $RELEASE; then
    # The incremental build also sends them looking for frameworks in a folder of .build; like a
    # release, the app looks only inside itself.
    for binary in "$APP/Contents/MacOS/Glance" "$APP/Contents/Library/HelperTools/GlancePowerHelper" \
        "$FRAMEWORKS/libGlanceNowPlaying.dylib"; do
        rpaths=$(otool -l "$binary" | sed -n 's/^ *path \(\/.*\) (offset [0-9]*)$/\1/p')
        for rpath in ${(f)rpaths}; do
            install_name_tool -delete_rpath "$rpath" "$binary"
        done
    done
fi
cp Resources/Info.plist "$PLIST"
# AirPods and Beats turning, drawn from their makers' 3D models (see Tools/DeviceClips), shown
# beside the camera as they connect.
mkdir -p "$APP/Contents/Resources"
cp -R Resources/Headphones "$APP/Contents/Resources/"
compile_resources() {
    # Glance's words in every language macOS comes in, from the String Catalogs. macOS picks the language.
    xcrun xcstringstool compile Resources/Localizable.xcstrings --output-directory "$1" >/dev/null
    xcrun xcstringstool compile Resources/InfoPlist.xcstrings --output-directory "$1" >/dev/null
    # The app icon's layers, which macOS lights as glass and redraws in each icon style.
    xcrun actool Resources/AppIcon.icon --compile "$1" --platform macosx \
        --target-device mac --minimum-deployment-target 26.0 --app-icon AppIcon \
        --output-partial-info-plist build/AppIcon-Info.plist >/dev/null
    # What Glance can do in Shortcuts and Spotlight, and the buttons of its Live Activities in the menu
    # bar, which are listed for the extension they're in too.
    local live=Sources/Glance/Onboarding/TourActivity.swift
    list_actions "$1" Glance 26.0 Sources/Glance/App/GlanceIntents.swift "$live" && list_actions "$1/GlanceLive" GlanceLive 27.3 "$live"
}
# As Xcode lists them for an app of its own: the compiler writes down what the actions' files declare,
# and a tool turns that into the list macOS reads. Into a folder, for a module, from a macOS on.
list_actions() {
    local out=$1 module=$2 least=$3 work=$PWD/build/Actions
    local sdk=$(xcrun --show-sdk-path) toolchain=${$(xcrun --find swiftc):h:h:h} target=arm64-apple-macos$least
    shift 3
    rm -rf "$work"
    mkdir -p "$work" "$out"
    plutil -extract constValueProtocols json -o "$work/protocols.json" "$toolchain/usr/share/swift/SwiftConstantValues/AppIntents.json"
    xcrun swiftc -swift-version 5 -module-name "$module" -parse-as-library -wmo -target "$target" -sdk "$sdk" \
        -c "$@" -o "$work/actions.o" -emit-const-values -emit-const-values-path "$work/actions.swiftconstvalues" \
        -Xfrontend -const-gather-protocols-file -Xfrontend "$work/protocols.json"
    print -rl -- "$PWD/"${^@} >"$work/sources"
    print -r -- "$work/actions.swiftconstvalues" >"$work/values"
    xcrun appintentsmetadataprocessor --output "$out" --toolchain-dir "$toolchain" --module-name "$module" \
        --sdk-root "$sdk" --xcode-version "$(xcodebuild -version | sed -n 's/^Build version //p')" \
        --platform-family macOS --deployment-target "$least" --target-triple "$target" \
        --source-file-list "$work/sources" --swift-const-vals-list "$work/values" --force >/dev/null 2>&1
    rm -rf "$work"
    [[ -f "$out/Metadata.appintents/extract.actionsdata" ]]
}
if $RELEASE; then
    compile_resources "$APP/Contents/Resources"
else
    # They take a few seconds to compile, so what they compile to is kept, and compiled again only
    # when the catalogs, the icon, the actions, the steps above or Xcode's SDK change.
    COMPILED=.build/app/resources
    SOURCES=$({
        functions compile_resources list_actions
        xcrun --show-sdk-build-version
        find Resources/*.xcstrings Resources/AppIcon.icon Sources/Glance/App/GlanceIntents.swift \
            Sources/Glance/Onboarding/TourActivity.swift -type f -print0 | sort -z | xargs -0 shasum
    } | shasum)
    if [[ "$(cat "$COMPILED.sources" 2>/dev/null)" != "$SOURCES" ]]; then
        rm -rf "$COMPILED" "$COMPILED.sources"
        mkdir -p "$COMPILED"
        compile_resources "$COMPILED"
        print -r -- "$SOURCES" >"$COMPILED.sources"
    fi
    ditto "$COMPILED" "$APP/Contents/Resources"
fi
mv "$APP/Contents/Resources/GlanceLive/Metadata.appintents" "$LIVE/Contents/Resources/"
rmdir "$APP/Contents/Resources/GlanceLive"
# Glance Tray in the Share menu, and what's in Glance's Live Activities in the menu bar: app extensions,
# at the app's own version.
for extension in "$SHARE" "$LIVE"; do
    name=${extension:t:r}
    cp "$PRODUCTS/$name" "$extension/Contents/MacOS/$name"
    cp "Resources/$name-Info.plist" "$extension/Contents/Info.plist"
    for key in CFBundleShortVersionString CFBundleVersion; do
        /usr/libexec/PlistBuddy -c "Set :$key $(/usr/libexec/PlistBuddy -c "Print :$key" "$PLIST")" "$extension/Contents/Info.plist"
    done
done
if ! $RELEASE; then
    # Lets the running app find its way back here for the Rebuild menu item.
    /usr/libexec/PlistBuddy -c "Add :GlanceSourceDirectory string $PWD" "$PLIST"
    /usr/libexec/PlistBuddy -c "Add :GlanceBuildDate string $(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$PLIST"
fi

# Sign with the Apple Development identity when there is one: unlike an ad-hoc signature it
# stays the same across builds, so macOS remembers permissions such as controlling Spotify.
# Inside out: Sparkle's helpers, Sparkle, the Now Playing helper, the extensions in their sandbox, the
# other helpers, then the app around them.
IDENTITY=$(security find-identity -v -p codesigning | grep -m1 -o '"Apple Development[^"]*"' | tr -d '"' || true)
sign() { codesign --force --sign "${IDENTITY:--}" "$@" >/dev/null 2>&1; }
SPARKLE="$FRAMEWORKS/Sparkle.framework/Versions/B"
sign "$SPARKLE/Autoupdate"
sign "$SPARKLE/Updater.app"
sign "$FRAMEWORKS/Sparkle.framework"
sign "$FRAMEWORKS/libGlanceNowPlaying.dylib"
sign --entitlements Resources/GlanceShare.entitlements "$SHARE"
sign --entitlements Resources/GlanceLive.entitlements "$LIVE"
sign --identifier dev.vibe.Glance.Pills "$APP/Contents/Helpers/GlancePills"
sign --identifier dev.vibe.Glance.PillsCatalyst "$APP/Contents/Helpers/GlancePillsCatalyst"
sign --identifier dev.vibe.Glance.PowerControl "$APP/Contents/Library/HelperTools/GlancePowerHelper"
sign "$APP"
echo "Built $APP"

# Erases all Glance keeps on this Mac, once it has quit and the new build is there to replace it. A
# part that can't be erased is left, so Glance still opens.
reset_glance() {
    local library="${HOME:?}/Library" id=dev.vibe.Glance
    # Its login item and power control helper, which only Glance itself can take back.
    "$APP/Contents/MacOS/Glance" --unregister >/dev/null 2>&1 || true
    # To the Trash, as words and pictures in the tray may be nowhere else.
    if [[ -d "$library/Application Support/$id" ]]; then
        trash "$library/Application Support/$id" || true
    fi
    rm -rf "$library/Caches/$id" "$library/HTTPStorages/$id" "$library/HTTPStorages/$id.binarycookies" \
        "$library/WebKit/$id" "$library/Saved Application State/$id.savedState" || true
    # Through macOS's own tool, as settings are kept in memory too.
    defaults delete "$id" >/dev/null 2>&1 || true
    # Every permission, so macOS asks for each again, but the one to the Documents folder: this build
    # may be in it, and macOS would ask before Glance has even opened, which an installed copy never does.
    # macOS is told of the new build first. Left to find out by itself, it dropped the old one at the first of
    # these and knew of no Glance for the rest, so what was allowed stayed so and the tour didn't ask.
    local service register=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    "$register" -f "$PWD/$APP" || true
    for service in Accessibility AddressBook AppleEvents AudioCapture BluetoothAlways ListenEvent MediaLibrary Microphone \
        PostEvent ScreenCapture SystemPolicyAllFiles SystemPolicyDesktopFolder SystemPolicyDownloadsFolder; do
        # Should macOS still have lost sight of it, once more, told of it again.
        tccutil reset "$service" "$id" >/dev/null 2>&1 || {
            "$register" -f "$PWD/$APP" || true
            tccutil reset "$service" "$id" >/dev/null 2>&1 || true
        }
    done
}

if $RUN; then
    # Tells the old copy it's quitting to be opened again, so what it hides in the menu bar stays
    # hidden for the new one (see Relaunch.swift).
    # Not when all it keeps is erased: which ones it hid goes too, so the old copy shows them again.
    $RESET || touch "$(getconf DARWIN_USER_TEMP_DIR)dev.vibe.Glance.relaunch"
    # -a: also match ancestors, since Rebuild runs this script as a child of Glance itself.
    pkill -a -x Glance 2>/dev/null || true
    # macOS keeps the extension running, as it was built before.
    pkill -a -x GlanceLive 2>/dev/null || true
    # Nor do its helpers' windows stay behind for the new one's first seconds.
    pkill -a -f 'Glance\.app/Contents/Helpers/GlancePills' 2>/dev/null || true
    # Wait for the old copy to exit, or `open` just re-activates it.
    while pgrep -a -x Glance >/dev/null; do sleep 0.1; done
    if $RESET; then reset_glance; fi
    # Launch Services can still be letting go of the old copy; try once more after a moment.
    # --onboarding: the welcome tour opens with each new build, as on a first launch.
    open "$APP" --args --onboarding || { sleep 1; open "$APP" --args --onboarding; }
fi
