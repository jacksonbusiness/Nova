#!/bin/bash
# Builds controller_probe against the real NOVACore and NOVASystem sources. Output goes to a temp directory.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
NK="$REPO/Packages/NOVAKit/Sources"
OUT="$(mktemp -d "${TMPDIR:-/tmp}/controller-probe.XXXXXX")"
cd "$OUT"
swiftc -swift-version 6 -parse-as-library -emit-module -emit-library -module-name NOVACore \
    -Xlinker -install_name -Xlinker @rpath/libNOVACore.dylib -o libNOVACore.dylib $NK/NOVACore/*.swift -emit-module-path NOVACore.swiftmodule
swiftc -swift-version 6 -parse-as-library -emit-library -module-name NOVASystem -I . -L . -lNOVACore \
    -Xlinker -install_name -Xlinker @rpath/libNOVASystem.dylib -o libNOVASystem.dylib $NK/NOVASystem/*.swift -emit-module -emit-module-path NOVASystem.swiftmodule \
    -framework IOKit -framework AppKit
swiftc -swift-version 5 -module-name ControllerProbe -I . -L . -lNOVACore -lNOVASystem \
    -Xlinker -rpath -Xlinker "$OUT" "$HERE/main.swift" -o controller_probe
echo "$OUT/controller_probe"
