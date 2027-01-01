#!/bin/sh
set -eu

project_dir="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$project_dir"

developer_dir="$(xcode-select -p)"
frameworks="$developer_dir/Library/Developer/Frameworks"
libraries="$developer_dir/Library/Developer/usr/lib"

# Standalone Command Line Tools do not put Swift Testing on SwiftPM's default search paths.
if [ -d "$frameworks/Testing.framework" ] && [ -f "$libraries/lib_TestingInterop.dylib" ]; then
    exec swift test --disable-xctest \
        -Xswiftc -F -Xswiftc "$frameworks" \
        -Xlinker -rpath -Xlinker "$frameworks" \
        -Xlinker -rpath -Xlinker "$libraries"
fi

exec swift test --disable-xctest
