#!/bin/bash
# Builds OpenCascade for Linux, x86_64 and arm64, with the same version, patches and options as
# build-occt.sh, and packs it for SwiftPM as Libraries/OCCT-linux.artifactbundle.zip.
#
#   CLANG=/path/to/swift-6.2/usr/bin ./build-occt-linux.sh [x86_64] [aarch64]
#
# It runs on Linux x86_64 and needs git, curl, python3, zip, and the clang and lld of a Swift
# toolchain, so both the kernel and the code that calls it come from one compiler, as on the Mac.
# It compiles against the C library of 2018 (glibc 2.28) and the C++ library of GCC 11, taken from
# conda-forge, so the result links on Ubuntu 22.04, Debian 12 and anything later.
# About 25 minutes for each processor on 4 cores.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
LIBRARIES_DIR="${LIBRARIES_DIR:-$PROJECT_DIR/Libraries}"
CLANG="${CLANG:-$(dirname "$(command -v swift)")}"
[ -x "$CLANG/clang++" ] || { echo "ERROR: no clang++ in '$CLANG'. Set CLANG to a Swift toolchain's usr/bin." >&2; exit 1; }
ARCHS=("$@"); [ $# -gt 0 ] || ARCHS=(x86_64 aarch64)
JOBS="${JOBS:-$(nproc)}"

# the version and the list of toolkits live in build-occt.sh, so the two kernels can't drift apart
OCCT_VERSION=$(sed -n 's/^OCCT_VERSION="\(.*\)"/\1/p' "$SCRIPT_DIR/build-occt.sh")
REQUIRED_TOOLKITS=$(sed -n 's/^REQUIRED_TOOLKITS="\(.*\)"/\1/p' "$SCRIPT_DIR/build-occt.sh")
OCCT_TAG="V${OCCT_VERSION//./_}"
[ -n "$OCCT_VERSION" ] && [ -n "$REQUIRED_TOOLKITS" ] || { echo "ERROR: can't read build-occt.sh" >&2; exit 1; }

source "$SCRIPT_DIR/lib/file-prefix-map.sh"
source "$SCRIPT_DIR/lib/apply-patches.sh"
mkdir -p "$LIBRARIES_DIR"; cd "$LIBRARIES_DIR"

if [ ! -d occt-src ]; then
    git clone --depth 1 --branch "$OCCT_TAG" https://github.com/Open-Cascade-SAS/OCCT.git occt-src
fi
[ "$(git -C occt-src describe --tags --exact-match HEAD)" = "$OCCT_TAG" ] || { echo "ERROR: occt-src isn't at $OCCT_TAG" >&2; exit 1; }
apply_patch_dir "$SCRIPT_DIR/patches" "local OCCT patches"

# --- the libraries to compile against, and cmake, ninja and rapidjson
TC="$LIBRARIES_DIR/linux-toolchain"
if [ ! -d "$TC/tools" ]; then
    mkdir -p "$TC/bin"
    curl -fsSL https://conda.anaconda.org/conda-forge/linux-64/micromamba-2.9.0-0.tar.bz2 | tar xj -C "$TC" bin/micromamba
fi
conda() { "$TC/bin/micromamba" create --yes --quiet --root-prefix "$TC/mamba" --channel conda-forge --override-channels --prefix "$@"; }
[ -d "$TC/tools" ] || conda "$TC/tools" cmake ninja rapidjson

for ARCH in "${ARCHS[@]}"; do
    TRIPLE="$ARCH-conda-linux-gnu"
    PLATFORM=64; [ "$ARCH" = aarch64 ] && PLATFORM=aarch64
    [ -d "$TC/$ARCH" ] || conda "$TC/$ARCH" "gxx_linux-$PLATFORM=11" "sysroot_linux-$PLATFORM=2.28"
    FLAGS="--target=$TRIPLE --sysroot=$TC/$ARCH/$TRIPLE/sysroot --gcc-install-dir=$TC/$ARCH/lib/gcc/$TRIPLE/11.4.0 $(file_prefix_map_flags)"

    # one that finished is used again: delete it after a change to the version, the patches or the options below
    if [ -f "occt-install-linux-$ARCH/complete" ]; then echo ">>> $ARCH is built already"; continue; fi
    echo ">>> Building OpenCascade $OCCT_VERSION for $ARCH"
    rm -rf "occt-install-linux-$ARCH"
    # position-independent code, as Swift's programs on Linux are
    "$TC/tools/bin/cmake" -S occt-src -B "occt-build-linux-$ARCH" -G Ninja \
        -DCMAKE_MAKE_PROGRAM="$TC/tools/bin/ninja" \
        -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR="$ARCH" \
        -DCMAKE_C_COMPILER="$CLANG/clang" -DCMAKE_CXX_COMPILER="$CLANG/clang++" \
        -DCMAKE_AR="$CLANG/llvm-ar" -DCMAKE_RANLIB="$(command -v "$CLANG/llvm-ranlib" || echo "$TC/$ARCH/bin/$TRIPLE-ranlib")" \
        -DCMAKE_C_FLAGS="$FLAGS" -DCMAKE_CXX_FLAGS="$FLAGS" \
        -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_CXX_STANDARD=17 \
        -DCMAKE_INSTALL_PREFIX="$LIBRARIES_DIR/occt-install-linux-$ARCH" \
        -DBUILD_LIBRARY_TYPE=Static \
        -DBUILD_MODULE_ApplicationFramework=OFF -DBUILD_MODULE_DataExchange=ON -DBUILD_MODULE_Draw=OFF \
        -DBUILD_MODULE_FoundationClasses=ON -DBUILD_MODULE_ModelingAlgorithms=ON -DBUILD_MODULE_ModelingData=ON \
        -DBUILD_MODULE_Visualization=OFF -DBUILD_SAMPLES_QT=OFF -DBUILD_DOC_Overview=OFF -DBUILD_PATCH=OFF \
        -DUSE_RAPIDJSON=ON -D3RDPARTY_RAPIDJSON_DIR="$TC/tools/include" \
        -DUSE_FREETYPE=OFF -DUSE_FREEIMAGE=OFF -DUSE_TBB=OFF -DUSE_VTK=OFF -DUSE_OPENGL=OFF -DUSE_GLES2=OFF \
        -DUSE_D3D=OFF -DUSE_DRACO=OFF -DUSE_FFMPEG=OFF -DUSE_OPENVR=OFF -DUSE_XLIB=OFF -DUSE_TCL=OFF \
        -DINSTALL_SAMPLES=OFF -DINSTALL_TEST_CASES=OFF -DINSTALL_DOC_Overview=OFF
    # -k 0: a sample program that can't link doesn't stop the libraries. What is missing is found just below
    "$TC/tools/bin/ninja" -C "occt-build-linux-$ARCH" -j "$JOBS" -k 0 || true
    "$TC/tools/bin/cmake" --install "occt-build-linux-$ARCH"
    for tk in $REQUIRED_TOOLKITS; do
        [ -f "occt-install-linux-$ARCH/lib/lib$tk.a" ] || { echo "ERROR: lib$tk.a wasn't built for $ARCH" >&2; exit 1; }
    done
    touch "occt-install-linux-$ARCH/complete"
done

# --- one library for each processor, with the headers beside them, as SwiftPM reads a binary target on Linux (SE-0482)
BUNDLE=OCCT-linux.artifactbundle
rm -rf "$BUNDLE" "$BUNDLE.zip"; mkdir -p "$BUNDLE/include"
VARIANTS=()
for ARCH in "${ARCHS[@]}"; do
    mkdir -p "$BUNDLE/$ARCH"
    { echo "create $BUNDLE/$ARCH/libOCCT.a"
      for lib in "occt-install-linux-$ARCH"/lib/*.a; do echo "addlib $lib"; done
      echo save; echo end; } | "$CLANG/llvm-ar" -M
    # without looking for the home folder too: "/root" is in a help text, and the library folder is looked for anyway
    (HOME=/ require_no_build_paths "$BUNDLE/$ARCH/libOCCT.a")
    cp -R "occt-install-linux-$ARCH"/include/opencascade/. "$BUNDLE/include/"  # the same for each processor
    VARIANTS+=("{\"path\": \"$ARCH/libOCCT.a\", \"supportedTriples\": [\"$ARCH-unknown-linux-gnu\"], \"staticLibraryMetadata\": {\"headerPaths\": [\"include\"]}}")
done
python3 "$SCRIPT_DIR/emit-kernel-fixes-header.py" --flavour carry --occt-version "$OCCT_VERSION" \
    --patches-dir "$SCRIPT_DIR/patches" --out "$BUNDLE/include/OCCTKernelFixes.h"
cp "$PROJECT_DIR/LICENSE" "$PROJECT_DIR/OCCT_LGPL_EXCEPTION.md" "$BUNDLE/"
(IFS=,; echo "{\"schemaVersion\": \"1.0\", \"artifacts\": {\"OCCT\": {\"type\": \"staticLibrary\", \"version\": \"$OCCT_VERSION\", \"variants\": [${VARIANTS[*]}]}}}") \
    | python3 -m json.tool > "$BUNDLE/info.json"
zip -qr "$BUNDLE.zip" "$BUNDLE"
echo "Ready: $LIBRARIES_DIR/$BUNDLE.zip"
sha256sum "$BUNDLE.zip"
