#!/bin/zsh
# Makes the disk image that other people download, from one commit:   ./recorder/dmg.sh [commit]
# It never touches the installed app, and runs no tests: run "build.sh check" on the same commit first.
#
# The identifier below is the same for every release: with another one, every user has to give the permissions again, and no app out there
# takes the update. Set APP_ID=test... only for an image that nobody gets.
#
# Signing: with a "Developer ID Application" certificate in the keychain, it is signed for everybody. With NOTARY=<profile> as well,
# Apple checks it and macOS opens it without a warning. See docs/releasing.md. Without them it still works, but macOS blocks the
# first start, and the window of the disk image says how to allow it.
#
# Updates: the app has Sparkle in it, and takes a new version only if it is signed with the key that belongs to SUPublicEDKey in
# Info.plist. That key is in the keychain of whoever makes the releases, and nowhere else. See docs/releasing.md.
set -e
cd "${0:A:h}"
APP_ID=${APP_ID:-com.cellinilabs.mycelium}
[[ $APP_ID == com.cellinilabs.mycelium || -z $DOWNLOADS ]] || { echo "Stopped: a release needs the identifier com.cellinilabs.mycelium, not $APP_ID."; exit 1; }
commit=$(git rev-parse --verify "${1:-HEAD}^{commit}")
work=build/dmg
[[ -d $work/volume/.background ]] && hdiutil detach -quiet $work/volume   # left behind if it was stopped halfway
rm -rf $work
mkdir -p $work/source $work/volume
./sparkle.sh
./llama.sh
sparkle=build/sparkle llama=build/llama
# Only what is in the commit, so that nothing unsaved gets in.
git -C .. archive $commit recorder/Sources recorder/Info.plist recorder/Icon recorder/Introduction | tar x -C $work/source
source=$work/source/recorder

read_plist() { plutil -extract $1 raw $source/Info.plist }
name=$(read_plist CFBundleName) version=$(read_plist CFBundleShortVersionString) program=$(read_plist CFBundleExecutable)
read_plist SUPublicEDKey > /dev/null || { echo "Stopped: Info.plist has no SUPublicEDKey, so this app could never be updated. See docs/releasing.md."; exit 1; }
app=$work/$name.app helpers=$app/Contents/MacOS
mkdir -p $helpers $app/Contents/Helpers $app/Contents/Resources
swiftc -O -I $sparkle/include/Sparkle -Xcc -I$sparkle/include -L $sparkle -lSparkle -Xlinker -ObjC -framework WebKit -framework SystemConfiguration -target arm64-apple-macos$(read_plist LSMinimumSystemVersion) -parse-as-library $source/Sources/*.swift -o $app/Contents/MacOS/$program
# The two programs that swap the app after it has quit, and the windows. Sparkle looks for them here.
ditto $sparkle/release/Sparkle.framework/Versions/B/Autoupdate $helpers/Autoupdate
ditto $sparkle/release/Sparkle.framework/Versions/B/Updater.app $helpers/Updater.app
cp -R $sparkle/release/Sparkle.framework/Versions/B/Resources/{SUUpdateAlert.nib,SUUpdatePermissionPrompt.nib,ReleaseNotesColorStyle.css} $app/Contents/Resources/
strip -x $app/Contents/MacOS/$program
cp $source/Info.plist $app/Contents/Info.plist
cp $source/Icon/*.icns $source/Icon/*.svg $source/Introduction/Introduction.mp4 $app/Contents/Resources/
cp $sparkle/release/LICENSE $app/Contents/Resources/Sparkle-LICENSE
# What runs Qwen. Qwen itself, 6 GB, is not in here: Mycelium downloads it if you press the button in Settings > AI.
cp $llama/llama-server $app/Contents/Helpers/llama-server
cp $llama/llama.cpp-LICENSES $app/Contents/Resources/llama.cpp-LICENSES
# The time of the commit. It never goes down, also if the history starts anew, as the number of commits would. Or nobody would get updates.
plutil -replace CFBundleVersion -string $(TZ=UTC git log -1 --date=format-local:%Y%m%d.%H%M --format=%cd $commit) $app/Contents/Info.plist
plutil -replace CFBundleIdentifier -string $APP_ID $app/Contents/Info.plist
plutil -insert SourceCommit -string $commit $app/Contents/Info.plist

developer=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)
if [[ -n $developer ]]; then
    sign=(codesign --force --timestamp --options runtime --sign $developer)
elif [[ -n $NOTARY ]]; then
    echo "NOTARY needs a Developer ID Application certificate, and there is none in the keychain."; exit 1
else
    # No certificate. macOS then sees every version as a new app, so an update asks for the permissions again.
    sign=(codesign --force --options runtime --sign -)
fi
# From the inside out.
for part in $app/Contents/Helpers/llama-server $helpers/Autoupdate $helpers/Updater.app $app; do $sign $part; done
codesign --verify --strict --deep $app

file=build/$name-$version.dmg
hdiutil create -quiet -size 100m -fs HFS+ -volname $name $work/draft.dmg
hdiutil attach -quiet -nobrowse -noautoopen -mountpoint $work/volume $work/draft.dmg
trap 'hdiutil detach -quiet -force $work/volume 2>/dev/null || true' EXIT
ditto $app $work/volume/$name.app
ln -s /Applications $work/volume/Applications
swiftc Installer/layout.swift -o $work/layout
$work/layout $PWD/$work/volume $name ${NOTARY:+signed}
hdiutil detach -quiet $work/volume
trap - EXIT
rm -f $file
hdiutil convert -quiet $work/draft.dmg -format ULFO -o $file

if [[ -n $developer ]]; then codesign --timestamp --sign "$developer" $file; fi
if [[ -n $NOTARY ]]; then
    xcrun notarytool submit $file --keychain-profile $NOTARY --wait
    xcrun stapler staple $file
    spctl --assess --type open --context context:primary-signature --verbose $file
fi
hdiutil verify -quiet $file
(cd build && shasum -a 256 $name-$version.dmg | tee $name-$version.dmg.sha256)
# What the app reads to learn about this version. Signed, like the disk image it points to.
if [[ -n $DOWNLOADS ]]; then
    rm -rf build/release
    mkdir build/release
    cp $file build/release/
    git show $commit:docs/news/$version.md > build/release/$name-$version.md
    $sparkle/release/bin/generate_appcast --account mycelium-release --maximum-deltas 0 --embed-release-notes --download-url-prefix $DOWNLOADS build/release
    $sparkle/release/bin/sign_update --account mycelium-release --verify build/release/appcast.xml
    $sparkle/release/bin/sign_update --account mycelium-release --verify build/release/$name-$version.dmg $(sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p' build/release/appcast.xml)
fi
echo "Made $file from ${commit:0:7}, as $APP_ID, signed by: ${developer:-nobody}, checked by Apple: $([[ -n $NOTARY ]] && echo yes || echo no)"
