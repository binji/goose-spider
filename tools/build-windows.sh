#!/bin/sh
# tools/build-windows.sh: cross-compiles spider.exe for Windows with mingw-w64,
# doing by hand what `goose build` does natively: the packages' C (gfx with
# SDL3, gfx2d's text layer) through CMake, the Goose runtime, and the program's
# generated C, linked statically. Writes build-windows/spider.exe and copies
# assets/ beside it.
#
#   tools/build-windows.sh            GOOSE names the compiler (default: goose)
#   wine build-windows/spider.exe     try it
set -eu

GOOSE=${GOOSE:-goose}
CROSS=${CROSS:-x86_64-w64-mingw32}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=$ROOT/build-windows
GFX=$(cd "$ROOT/../goose_gfx" && pwd)
GFX2D=$(cd "$ROOT/../goose_gfx2d" && pwd)
GOOSE_SRC=$(cd "$(dirname "$(command -v "$GOOSE")")/.." && pwd)
mkdir -p "$OUT"

# The CMake toolchain for the cross compiler.
cat > "$OUT/toolchain.cmake" <<EOF
set(CMAKE_SYSTEM_NAME Windows)
set(CMAKE_SYSTEM_PROCESSOR x86_64)
set(CMAKE_C_COMPILER $CROSS-gcc)
set(CMAKE_CXX_COMPILER $CROSS-g++)
set(CMAKE_RC_COMPILER $CROSS-windres)
set(CMAKE_FIND_ROOT_PATH /usr/$CROSS)
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
EOF

# The program's C first: it also leaves goose.h and the runtime in GOOSE_HOME.
echo "== spider.c"
"$GOOSE" -o "$OUT/spider.c" "$ROOT/spider.goose" 2>&1 | grep -E '^[a-z_]+\.goose:[0-9]+: error' || true
test -s "$OUT/spider.c"

GOOSE_H=$(find "${GOOSE_HOME:-$HOME/.goose}/build/pkg" -name goose.h -path '*/include/*' | head -1)
RUNTIME=$(ls -t "${GOOSE_HOME:-$HOME/.goose}"/build/runtime/*/*/goose_runtime.c | head -1)
test -n "$GOOSE_H" && test -n "$RUNTIME"
mkdir -p "$OUT/include"
cp "$GOOSE_H" "$OUT/include/"

# Each package's static libraries, through a wrapper project like the one
# goose writes, whose probe executable's link line is the package's closure.
package() {  # name dir target
    name=$1; dir=$2; target=$3
    w=$OUT/pkg-$name
    mkdir -p "$w/src"
    cat > "$w/src/CMakeLists.txt" <<EOF
cmake_minimum_required(VERSION 3.20)
project(goose_pkg_$name C CXX)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
include_directories("$OUT/include")
add_subdirectory("$dir" pkg EXCLUDE_FROM_ALL)
file(WRITE "\${CMAKE_BINARY_DIR}/probe.c" "int main(void) { return 0; }\n")
add_executable(goose_linkprobe "\${CMAKE_BINARY_DIR}/probe.c")
target_link_libraries(goose_linkprobe PRIVATE $target)
EOF
    echo "== package $name"
    cmake -S "$w/src" -B "$w/build" -G Ninja -DCMAKE_BUILD_TYPE=Release \
          -DCMAKE_TOOLCHAIN_FILE="$OUT/toolchain.cmake" > "$w/configure.log" 2>&1 \
        || { tail -30 "$w/configure.log"; exit 1; }
    cmake --build "$w/build" --target goose_linkprobe > "$w/build.log" 2>&1 \
        || { tail -30 "$w/build.log"; exit 1; }
    # The link line, less the compiler, the probe and its output.
    (cd "$w/build" && ninja -t commands goose_linkprobe | tail -1) |
        sed 's/^.*-o goose_linkprobe.exe//; s/-Wl,--out-implib,[^ ]*//; s/-Wl,--major-image-version,[^ ]*//; s/-Wl,--minor-image-version,[^ ]*//' |
        tr ' ' '\n' | grep -v -e '^$' -e 'probe' -e '^&&$' -e '^:$' |
        sed "s|^\([^-/][^ ]*\.a\)$|$w/build/\1|" > "$w/link.rsp"
}
package gfx "$GFX" goose_gfx_package
package gfx2d "$GFX2D" goose_gfx2d_package

echo "== runtime"
$CROSS-gcc -O2 -I"$OUT/include" -c "$RUNTIME" -o "$OUT/goose_runtime.o"

echo "== spider.exe"
# Static libgcc and winpthreads, so the .exe needs no mingw DLLs beside it.
$CROSS-gcc -O2 -I"$OUT/include" "$OUT/spider.c" "$OUT/goose_runtime.o" -o "$OUT/spider.exe" \
    @"$OUT/pkg-gfx/link.rsp" @"$OUT/pkg-gfx2d/link.rsp" \
    -static -static-libgcc -lm -lpthread

rm -rf "$OUT/assets"
cp -r "$ROOT/assets" "$OUT/assets"
echo "built $OUT/spider.exe"
