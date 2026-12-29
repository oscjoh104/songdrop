#!/bin/zsh
# Runs the tests. Works with Xcode, or with only Apple's Command Line Tools.
set -e
cd "${0:A:h}/.."
flags=()
tools="$(xcode-select -p)"
if [[ "$tools" == */CommandLineTools ]]; then
  flags=(-Xswiftc -plugin-path -Xswiftc "$tools/usr/lib/swift/host/plugins/testing"
         -Xlinker -rpath -Xlinker "$tools/Library/Developer/Frameworks"
         -Xlinker -rpath -Xlinker "$tools/Library/Developer/usr/lib")
fi
swift test "${flags[@]}" "$@"
