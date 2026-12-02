#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if [ "$(uname -s)" != "Darwin" ]; then
    echo "Run this script on a Mac with Xcode 27 or newer." >&2
    exit 1
fi
version=$(xcodebuild -version | awk '/^Xcode / { print $2 }')
major=$(echo "$version" | cut -d. -f1)
if [ "$major" -lt 27 ]; then
    echo "Xcode 27+ is required for iOS 27 ScreenCaptureKit declarations." >&2
    exit 1
fi
if [ "$#" -lt 1 ]; then
    echo "Usage: sh Scripts/build.sh preview|device|test [destination]" >&2
    exit 1
fi
mode="$1"
case "$mode" in
    preview)
        xcodebuild -project NDI120.xcodeproj -scheme NDI120 -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
        ;;
    device)
        xcodebuild -project NDI120.xcodeproj -scheme NDI120 -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -allowProvisioningUpdates build
        ;;
    test)
        if [ "$#" -lt 2 ]; then
            echo "Use: sh Scripts/build.sh test 'platform=iOS Simulator,id=YOUR_SIMULATOR_UDID'" >&2
            exit 1
        fi
        xcodebuild -project NDI120.xcodeproj -scheme NDI120 -configuration Debug -destination "$2" CODE_SIGNING_ALLOWED=NO test
        ;;
    *)
        echo "Usage: sh Scripts/build.sh preview|device|test [destination]" >&2
        exit 1
        ;;
esac
