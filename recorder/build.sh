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
# Qwen's program, if it was downloaded. Only this exact file is used. See "A stronger AI" in the README.
llama="$HOME/Library/Application Support/Mycelium/llama-b13714-bin-macos-arm64.tar.gz"
if [[ -f $llama ]]; then
    echo "f5464a9d940358a7a8eb4dadb1eadcfd63af488b5f40b0dde49f20b4b6d64ca6  $llama" | shasum -a 256 -c - > /dev/null
    mkdir -p $new/Contents/Helpers
    tar xzf $llama -C $new/Contents/Helpers --strip-components 1 'llama-b13714/llama-server' 'llama-b13714/*.dylib' 'llama-b13714/LICENSE'
    mv $new/Contents/Helpers/LICENSE $new/Contents/Resources/llama.cpp-LICENSE
fi
# With the same certificate each time, macOS should keep the permissions after a rebuild. Without it, they are lost.
identity="Recorder on this Mac"
security find-identity -p codesigning | grep -qF "\"$identity\"" || identity=-
# Not with the hardened runtime: that refuses the program's own libraries without a paid Apple account.
for file in $new/Contents/Helpers/*(N.); do codesign --force --sign "$identity" $file; done
codesign --force --options runtime --sign "$identity" $new
codesign --verify $new
rm -rf Mycelium.app
mv $new Mycelium.app
# The app was first called Recorder. The old name stays as a link, so that Claude Code still finds it.
rm -rf Recorder.app
ln -s Mycelium.app Recorder.app
echo "Built Mycelium.app, signed with: $identity. Quit the app and open Mycelium.app to use it."
