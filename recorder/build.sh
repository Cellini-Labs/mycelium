#!/bin/zsh
# Builds Mycelium.app and the tests, and runs the tests first. Needs only Apple's command line tools.
# "build.sh check" stops after the tests and leaves Mycelium.app alone, so macOS keeps its permissions.
set -e
cd "${0:A:h}"
flags=(-O -target arm64-apple-macos26.0)
mkdir -p build

# Everything except App.swift, because the tests have their own starting point.
parts=(Sources/*.swift)
swiftc $flags ${parts:#Sources/App.swift} Tests/*.swift -o build/tests &
tests=$!
swiftc $flags -parse-as-library Sources/*.swift -o build/Recorder &
app=$!
wait $tests
wait $app
./build/tests
[[ $1 == check ]] && exit

# Made and signed on the side, then swapped in. Copying over an app that is open makes macOS close it.
new=build/Mycelium.app
rm -rf $new
mkdir -p $new/Contents/MacOS $new/Contents/Resources
cp Info.plist $new/Contents/Info.plist
cp Icon/Mycelium.icns $new/Contents/Resources/Mycelium.icns
cp Icon/CelliniLabs.svg Introduction/Introduction.mp4 $new/Contents/Resources/
# The program inside keeps its first name, because Claude Code starts it by that name.
cp build/Recorder $new/Contents/MacOS/Recorder
# The program that runs Qwen, if you made it once with llama.sh, or if Qwen is on this Mac. See "A stronger AI" in the README.
if [[ -d build/llama || -f "$HOME/Library/Application Support/Mycelium/qwen3.5-9b.gguf" ]]; then
    ./llama.sh
    mkdir -p $new/Contents/Helpers
    cp build/llama/llama-server $new/Contents/Helpers/
    cp build/llama/llama.cpp-LICENSES $new/Contents/Resources/
fi
# With the same certificate each time, macOS should keep the permissions after a rebuild. Without it, they are lost.
identity="Recorder on this Mac"
security find-identity -p codesigning | grep -qF "\"$identity\"" || identity=-
for file in $new/Contents/Helpers/*(N.); do codesign --force --options runtime --sign "$identity" $file; done
codesign --force --options runtime --sign "$identity" $new
codesign --verify $new
rm -rf Mycelium.app
mv $new Mycelium.app
# The app was first called Recorder. The old name stays as a link, so that Claude Code still finds it.
rm -rf Recorder.app
ln -s Mycelium.app Recorder.app
echo "Built Mycelium.app, signed with: $identity. Quit the app and open Mycelium.app to use it."
