#!/bin/sh
set -eu
if [ "$PLATFORM_NAME" = "iphonesimulator" ]; then
    echo "note: Simulator preview: NDI transmission requires the iOS device SDK."
    exit 0
fi
header="$SRCROOT/Vendor/NDI/include/Processing.NDI.Lib.h"
library="$SRCROOT/Vendor/NDI/lib/iPhoneOS/libndi.a"
if [ ! -f "$header" ] || [ ! -f "$library" ]; then
    echo "error: Official NDI iOS SDK is missing. Run python3 Scripts/import_ndi.py /path/to/official-sdk before a device build." >&2
    exit 1
fi
