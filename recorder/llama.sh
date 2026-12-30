#!/bin/zsh
# Makes llama-server, the program that runs Qwen on this Mac (see "A stronger AI" in the README), from the source of llama.cpp, into
# build/llama: one program without libraries of its own, so that no other program can swap one, and the hardened runtime takes it.
# The finished one that llama.cpp offers has a chat website with hundreds of parts by others in it, and code for the internet. What is
# not there needs no licence and can't have a hole. It takes a few minutes, once.
set -e
cd "${0:A:h}"
version=b13714 commit=26d4e0308aaf6f47f3e44d93fd4086f0692ee86a
out=build/llama made=$(shasum -a 256 < llama.sh | cut -c1-16)   # made anew when this script changes
[[ -f $out/$made ]] && exit 0
rm -rf $out
mkdir -p $out/source
get() {   # address, file, checksum
    [[ -f $2 ]] || curl -fsSL -o $2 $1
    echo "$3  $2" | shasum -a 256 -c - > /dev/null
}
get https://github.com/ggml-org/llama.cpp/archive/$commit.tar.gz build/llama-source.tar.gz 8d68fce0dda48f2b540ed44c2d729ef4e3f9ee74379625ae79b3bdd8c90b9219
tar xzf build/llama-source.tar.gz -C $out/source --strip-components 1
cmake=$(command -v cmake || true)
if [[ -z $cmake ]]; then   # only for this, and it stays in build/
    get https://github.com/Kitware/CMake/releases/download/v4.5.2/cmake-4.5.2-macos-universal.tar.gz build/cmake.tar.gz 55d0cc30ab949dfa074a84cce5b90b45554ed035e032cd6470bc8dae09e86778
    mkdir -p $out/cmake
    tar xzf build/cmake.tar.gz -C $out/cmake --strip-components 1
    cmake=$PWD/$out/cmake/CMake.app/Contents/bin/cmake
fi
# GGML_NATIVE is off because a program made for this Mac's processor may not start on an older one. No website, no internet, no other
# programs started by it (LLAMA_SUBPROCESS), and no work for other computers (GGML_RPC).
# Its version is that of llama.cpp: without the first line, it would find the commit of this folder. And no names of folders of this Mac.
export GIT_CEILING_DIRECTORIES=$PWD/$out
paths=-ffile-prefix-map=$PWD/$out/source/=
$cmake -S $out/source -B $out/work -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=$(plutil -extract LSMinimumSystemVersion raw Info.plist) \
    -DLLAMA_BUILD_NUMBER=${version#b} -DLLAMA_BUILD_COMMIT=${commit:0:9} "-DCMAKE_C_FLAGS=$paths" "-DCMAKE_CXX_FLAGS=$paths" "-DCMAKE_OBJC_FLAGS=$paths" \
    -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DGGML_OPENMP=OFF -DGGML_RPC=OFF -DGGML_CCACHE=OFF \
    -DLLAMA_BUILD_UI=OFF -DLLAMA_USE_PREBUILT_UI=OFF -DLLAMA_OPENSSL=OFF -DLLAMA_SUBPROCESS=OFF -DLLAMA_BUILD_APP=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF > $out/log 2>&1 \
    && $cmake --build $out/work --target llama-server -j $(sysctl -n hw.ncpu) >> $out/log 2>&1 \
    || { tail -30 $out/log; echo "Stopped: llama-server could not be made."; exit 1; }
cp $out/work/bin/llama-server $out/llama-server
strip -x $out/llama-server
grep -aqF $PWD $out/llama-server && { echo "Stopped: llama-server has the name of this folder in it."; exit 1; }
# Only what macOS brings, or it would not start on another Mac.
otool -L $out/llama-server | tail -n +2 | grep -vE '^\s+(/usr/lib/|/System/Library/)' && { echo "Stopped: llama-server needs a library that is not part of macOS."; exit 1; }

# The licences of everything that is in it. The app carries this file.
source=$out/source
{
    echo "Mycelium runs Qwen with llama-server, made from llama.cpp $version, https://github.com/ggml-org/llama.cpp. These are the licences of what is in it."
    for part in "llama.cpp and ggml|LICENSE" "cpp-httplib|vendor/cpp-httplib/LICENSE" "JSON for Modern C++|licenses/LICENSE-jsonhpp" "Wuffs|vendor/wuffs/LICENSE" "xxHash|vendor/hash/xxhash/LICENSE" "SHA-256|vendor/hash/sha256/LICENSE" "rotate-bits|vendor/hash/rotate-bits/LICENSE.md"; do
        print -r -- $'\n\n==== '${part%%|*}$' ====\n'
        cat $source/${part#*|}
    done
    print -r -- $'\n\n==== llamafile (tinyBLAS) ====\n'
    sed -n '/^\/\/ Copyright/,/^\/\/ SOFTWARE/s/^\/\/ \{0,1\}//p' $source/ggml/src/ggml-cpu/llamafile/sgemm.cpp
    print -r -- $'\n\n==== YaRN, in ggml ====\n\nCopyright (c) 2023 Jeffrey Quesnelle and Bowen Peng. Under the MIT License, with the same words as that of llama.cpp above.'
    print -r -- $'\n\n==== miniaudio, subprocess.h and SHA-1 by Steve Reid ====\n\nIn the public domain.'
} > $out/llama.cpp-LICENSES
rm -rf $out/source $out/work $out/cmake
touch $out/$made
