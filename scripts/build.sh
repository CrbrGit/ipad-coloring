#!/usr/bin/env bash
# Runs on a Mac with Xcode 26 or later.
#   scripts/build.sh sim          build for the simulator and run all static checks
#   scripts/build.sh test [name]  unit and UI tests; name is a simulator, default "iPad Pro 13-inch (M5)";
#                                 set SIMULATOR_OS to choose its version
#   scripts/build.sh ipa          unsigned build/Coloring.ipa for AltStore or SideStore;
#                                 set LIBRARY_URL to the https address of a picture library to fetch pictures from
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate --quiet
common=(-project Coloring.xcodeproj -scheme Coloring -derivedDataPath build/dd CODE_SIGNING_ALLOWED=NO)
quiet() { xcodebuild "$@" -quiet; }

case "${1:-sim}" in
  sim)
    quiet build-for-testing "${common[@]}" -destination 'generic/platform=iOS Simulator'
    app=build/dd/Build/Products/Debug-iphonesimulator/Coloring.app
    scripts/check_privacy.sh "$app"
    python3 scripts/check_strings.py build/dd/Build/Intermediates.noindex
    ;;
  test)
    device=${2:-iPad Pro 13-inch (M5)}
    only=()
    [ -n "${3:-}" ] && only=(-only-testing:"$3")
    out="build/$(echo "$device-${3:-all}" | tr -c 'A-Za-z0-9\n' '_').xcresult"
    rm -rf "$out"
    set +e
    xcodebuild test-without-building "${common[@]}" -destination "platform=iOS Simulator,name=$device${SIMULATOR_OS:+,OS=$SIMULATOR_OS}" \
      -resultBundlePath "$out" ${only[@]+"${only[@]}"} -test-timeouts-enabled YES -default-test-execution-time-allowance 240 \
      | grep --line-buffered -E '^(Test|✔|✘|◇ Test|\*\*)|error:|failed|passed'
    status=${PIPESTATUS[0]}
    set -e
    xcrun xcresulttool get test-results summary --path "$out" | grep -E '"(result|passedTests|failedTests|skippedTests)"'
    exit "$status"
    ;;
  ipa)
    rm -rf build/Coloring.xcarchive build/Payload build/Coloring.ipa
    quiet archive "${common[@]}" -configuration Release -destination 'generic/platform=iOS' -archivePath build/Coloring.xcarchive "LIBRARY_URL=${LIBRARY_URL:-}"
    found=$(/usr/libexec/PlistBuddy -c 'Print :LibraryURL' build/Coloring.xcarchive/Products/Applications/Coloring.app/Info.plist)
    [ "$found" = "${LIBRARY_URL:-}" ] || { echo "The library address did not get into the app" >&2; exit 1; }
    if [ -n "$found" ]; then echo "fetches pictures from the library"; else echo "no library address: this app stays offline"; fi
    scripts/check_privacy.sh build/Coloring.xcarchive/Products/Applications/Coloring.app
    cp -R build/Coloring.xcarchive/Products/Applications build/Payload
    (cd build && zip -qry Coloring.ipa Payload -x '*.DS_Store' && rm -rf Payload)
    ls -l build/Coloring.ipa
    ;;
  *) echo "Unknown command: $1" >&2; exit 2 ;;
esac
