#!/bin/zsh
# Gets Sparkle, which finds and installs new versions, into build/sparkle: the tools for the releases, its two helper programs, and
# its code as a library that becomes part of Mycelium's own program (libSparkle.a). As a framework inside the app, another program
# could swap it, and get the permission to read the screen. Without a Developer ID, macOS would not even load it.
set -e
cd "${0:A:h}"
version=2.11.1 commit=7653e0fd5fedeac1951de8059ca891396f8b808c
out=build/sparkle made=$(shasum -a 256 < sparkle.sh | cut -c1-16)   # made anew when this script changes
[[ -f $out/$made ]] && exit 0
rm -rf $out
mkdir -p $out/release $out/source $out/objects $out/include/Sparkle
get() {   # address, file, checksum
    [[ -f $2 ]] || curl -fsSL -o $2 $1
    echo "$3  $2" | shasum -a 256 -c - > /dev/null
}
get https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz build/sparkle.tar.xz d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
get https://github.com/sparkle-project/Sparkle/archive/$commit.tar.gz build/sparkle-source.tar.gz 04864fe488392351a83486d51fed7225848a30173c4750bcb4128c6de61cf10b
tar xJf build/sparkle.tar.xz -C $out/release
tar xzf build/sparkle-source.tar.gz -C $out/source --strip-components 1

# The files of the target "Sparkle" in its Xcode project, without the old SUUpdater.
files=(${=$(python3 -I - $out/source/Sparkle.xcodeproj/project.pbxproj <<'P'
import re, sys
text = open(sys.argv[1]).read()
target = re.search(r'/\* Sparkle \*/ = \{\s*isa = PBXNativeTarget;.*?(\w{24}) /\* Sources \*/', text, re.S)[1]
part = re.search(target + r' /\* Sources \*/ = \{.*?files = \((.*?)\);', text, re.S)[1]
print(*[name for name in re.findall(r'/\* (\S+) in Sources \*/', part) if name != 'SUUpdater.m'])
P
)})
source=$out/source
flags=(-target arm64-apple-macos26.0 -Os -fobjc-arc -fmodules -fvisibility=hidden -fno-common -w -I$source/include)
for folder in Sparkle Autoupdate InstallerLauncher InstallerConnection InstallerStatus Downloader Sparkle/InstallerProgress Sparkle/Autoupdate Vendor/ed25519-sparkle/src Vendor/bsdiff; do flags+=(-I$source/$folder); done
# No packages, no patches, no old signatures, no helpers for the sandbox: what is not there can't have a hole.
flags+=('-DSPU_OBJC_DIRECT=__attribute__((objc_direct))' '-DSPU_OBJC_DIRECT_MEMBERS=__attribute__((objc_direct_members))' -DDEBUG=0 -DBUILDING_SPARKLE=1 -DSPARKLE_BUILD_UI_BITS=1
    -DSPARKLE_COPY_LOCALIZATIONS=0 -DSPARKLE_BUILD_LEGACY_SUUPDATER=0 -DSPARKLE_BUILD_PACKAGE_SUPPORT=0 -DSPARKLE_BUILD_LEGACY_DELTA_SUPPORT=0 -DSPARKLE_BUILD_BZIP2_DELTA_SUPPORT=0
    -DSPARKLE_BUILD_LEGACY_DSA_SUPPORT=0 -DGENERATE_APPCAST_BUILD_LEGACY_DSA_SUPPORT=0 -DSPARKLE_NORMALIZE_INSTALLED_APPLICATION_NAME=0
    -DINSTALLER_LAUNCHER_XPC_SERVICE_EMBEDDED=0 -DINSTALLER_CONNECTION_XPC_SERVICE_EMBEDDED=0 -DINSTALLER_STATUS_XPC_SERVICE_EMBEDDED=0 -DDOWNLOADER_XPC_SERVICE_EMBEDDED=0)
for pair in SPARKLE_BUNDLE_IDENTIFIER=org.sparkle-project.Sparkle CURRENT_PROJECT_VERSION=2070 MARKETING_VERSION=$version SPARKLE_RELAUNCH_TOOL_NAME=Autoupdate SPARKLE_INSTALLER_PROGRESS_TOOL_NAME=Updater \
    SPARKLE_INSTALLER_PROGRESS_TOOL_BUNDLE_ID=org.sparkle-project.Sparkle.Updater SPARKLE_ICON_NAME=AppIcon INSTALLER_LAUNCHER_NAME=Installer INSTALLER_LAUNCHER_BUNDLE_ID=org.sparkle-project.InstallerLauncher \
    INSTALLER_CONNECTION_NAME=InstallerConnection INSTALLER_CONNECTION_BUNDLE_ID=org.sparkle-project.InstallerConnection INSTALLER_STATUS_NAME=InstallerStatus INSTALLER_STATUS_BUNDLE_ID=org.sparkle-project.InstallerStatus \
    DOWNLOADER_NAME=Downloader DOWNLOADER_BUNDLE_ID=org.sparkle-project.DownloaderService; do flags+=("-D${pair%%=*}=\"${pair#*=}\""); done
mkdir $source/include
ln -s ../Sparkle $source/include/Sparkle   # its code says <Sparkle/...>, as if the framework were there
for name in $files; do
    clang $flags -c $source/(Sparkle|Autoupdate|InstallerLauncher|InstallerConnection|InstallerStatus|Downloader)/$name -o $out/objects/$name.o
done
for file in $source/Vendor/ed25519-sparkle/src/*.c; do clang -target arm64-apple-macos26.0 -Os -w -fvisibility=hidden -c $file -o $out/objects/${file:t}.o; done
libtool -static -no_warning_for_no_symbols -o $out/libSparkle.a $out/objects/*.o

cp $out/release/Sparkle.framework/Versions/B/Headers/*.h $out/include/Sparkle/
echo 'module Sparkle { umbrella header "Sparkle.h" export * }' > $out/include/Sparkle/module.modulemap
rm -rf $out/source $out/objects
touch $out/$made
