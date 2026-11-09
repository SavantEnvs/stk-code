#!/usr/bin/env bash
#
# mayhem/build.sh — build SuperTuxKart's fuzz harnesses and its known-answer oracle.
#
# Runs inside the commit image (mayhem/Dockerfile) as `mayhem` in /mayhem; offline and re-runnable.
# STK is built twice from the same tree as a server-only (headless) CMake build:
#   build-san/     $SANITIZER_FLAGS $DEBUG_FLAGS, linked into every fuzz + -standalone binary
#   build-normal/  upstream's normal flags, linked into the selftest that mayhem/test.sh runs
# STK has no unit-test suite of its own, so mayhem/selftest.cpp supplies the known-answer checks.
set -euo pipefail

[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${STANDALONE_FUZZ_MAIN:=}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"

# The compiler comes from the exported CC/CXX (found by name through PATH); passing -DCMAKE_C_COMPILER=clang again
# on a re-run mismatches the cached absolute path and makes cmake reset its cache.
CMAKE_COMMON=(-G Ninja -DCMAKE_BUILD_TYPE=Release
              -DSERVER_ONLY=ON -DCHECK_ASSETS=OFF -DUSE_WIIUSE=OFF -DBUILD_RECORDER=OFF)

# build_stk <dir> <flags>: configure, then build only the third-party libs and STK's own objects
# (not the supertuxkart executable: the harnesses supply main()).
build_stk() {
  local dir="$1" flags="$2"
  cmake -S "$SRC" -B "$dir" "${CMAKE_COMMON[@]}" -DCMAKE_C_FLAGS="$flags" -DCMAKE_CXX_FLAGS="$flags"
  local targets
  targets=$(cd "$dir" && ninja -t targets all | grep -E '^(lib/.*\.a|CMakeFiles/supertuxkart\.dir/src/.*\.o):' \
            | grep -v 'main\.cpp\.o:' | cut -d: -f1)
  # shellcheck disable=SC2086
  (cd "$dir" && ninja -j"$MAYHEM_JOBS" $targets)
  rm -f "$dir/libstk.a"
  (cd "$dir" && find CMakeFiles/supertuxkart.dir/src -name '*.o' ! -name main.cpp.o | sort | xargs ar qc libstk.a)
  ranlib "$dir/libstk.a"
}

# stk_libs <dir>: link line for STK's objects plus its bundled third-party libraries.
stk_libs() {
  local d="$1"
  echo "$d/libstk.a $d/lib/bullet/libbulletdynamics.a $d/lib/bullet/libbulletcollision.a" \
       "$d/lib/bullet/libbulletmath.a $d/lib/enet/libenet.a $d/lib/irrlicht/libstkirrlicht.a" \
       "$d/lib/angelscript/projects/cmake/libangelscript.a $d/lib/mcpp/libmcpp.a" \
       "-lcurl -lresolv -lcrypto -lz -lpthread"
}

INC=(-I"$SRC/src" -I"$SRC/lib/irrlicht/include" -I"$SRC/lib/bullet/src" -I"$SRC/lib/enet/include"
     -I"$SRC/lib/graphics_engine/include" -I"$SRC/lib/tinygettext/include")
TG_SRC=(dictionary dictionary_manager iconv language log plural_forms po_parser tinygettext unix_file_system)

# 1) The sanitized STK build, and the harnesses linked against it.
SAN_FLAGS="$SANITIZER_FLAGS $DEBUG_FLAGS -fsanitize=fuzzer-no-link"
build_stk "$SRC/build-san" "$SAN_FLAGS"

mkdir -p "$SRC/build-san/tg"
for f in "${TG_SRC[@]}"; do
  # shellcheck disable=SC2086
  $CXX $SAN_FLAGS -std=c++17 "${INC[@]}" -c "$SRC/lib/tinygettext/src/$f.cpp" -o "$SRC/build-san/tg/$f.o"
done
TG_OBJS=$(for f in "${TG_SRC[@]}"; do echo "$SRC/build-san/tg/$f.o"; done)

# shellcheck disable=SC2086
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c "$SRC/mayhem/lsan_off.cc" -o "$SRC/build-san/lsan_off.o"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$SRC/build-san/standalone_main.o"

link_harness() {  # <name> <extra objects/libs...>
  local name="$1"; shift
  $CXX $SAN_FLAGS -std=c++17 -DSERVER_ONLY "${INC[@]}" -c "$SRC/mayhem/$name.cpp" -o "$SRC/build-san/$name.o"
  # shellcheck disable=SC2086
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$SRC/build-san/$name.o" \
       "$SRC/build-san/lsan_off.o" "$@" -o "/mayhem/$name"
  # shellcheck disable=SC2086
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS "$SRC/build-san/$name.o" "$SRC/build-san/standalone_main.o" \
       "$SRC/build-san/lsan_off.o" "$@" -o "/mayhem/$name-standalone"
}

# shellcheck disable=SC2046
STK_SAN_LIBS=$(stk_libs "$SRC/build-san")
# shellcheck disable=SC2086
link_harness fuzz_network_string $STK_SAN_LIBS
# shellcheck disable=SC2086
link_harness fuzz_xml_node $STK_SAN_LIBS
# shellcheck disable=SC2086
link_harness fuzz_po_parser $TG_OBJS

# 2) The oracle: STK with upstream's normal flags, plus mayhem/selftest.cpp.
build_stk "$SRC/build-normal" "$COVERAGE_FLAGS"
mkdir -p "$SRC/build-normal/tg"
for f in "${TG_SRC[@]}"; do
  $CXX -O2 $COVERAGE_FLAGS -std=c++17 "${INC[@]}" -c "$SRC/lib/tinygettext/src/$f.cpp" -o "$SRC/build-normal/tg/$f.o"
done
TG_NORMAL=$(for f in "${TG_SRC[@]}"; do echo "$SRC/build-normal/tg/$f.o"; done)
STK_NORMAL_LIBS=$(stk_libs "$SRC/build-normal")
# shellcheck disable=SC2086
$CXX -O2 $COVERAGE_FLAGS -std=c++17 -DSERVER_ONLY "${INC[@]}" "$SRC/mayhem/selftest.cpp" $TG_NORMAL \
     $STK_NORMAL_LIBS -o /mayhem/stk_selftest
