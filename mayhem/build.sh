#!/usr/bin/env bash
#
# mayhem/build.sh — build the Cadence go-fuzz harnesses (mayhem/harness) as ASan libFuzzer
# binaries (go-fuzz-build -libfuzzer + clang link), plus the project's own test binaries.
#
# GOROOT/GOPATH/GOMODCACHE are pinned by the Dockerfile ENV under /opt/toolchains.
# AIR-GAPPED (SPEC §6.5): the module cache doubles as a file proxy ($GOMODCACHE/cache/download),
# listed first in GOPROXY, so the offline PATCH re-run resolves from it; the network is only a
# fallback for cache-misses on the first online build.
set -euo pipefail

[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
# The OSS-Fuzz Go path links libFuzzer with ASan only (keep ASan regardless of the base default).
: "${SANITIZER_FLAGS=-fsanitize=address}"
: "${MAYHEM_JOBS:=$(nproc)}"
export CC CXX LIB_FUZZING_ENGINE SANITIZER_FLAGS MAYHEM_JOBS
# DWARF < 4 (SPEC §6.2 item 10)
: "${GO_DEBUG_FLAGS:=-g -gdwarf-3}"

export GOFLAGS="${GOFLAGS:--mod=mod}"
export GOPROXY="${GOPROXY:-file://$(go env GOMODCACHE)/cache/download,https://proxy.golang.org,direct}"

SRC="${SRC:-/mayhem}"
cd "$SRC"
go version

# go-fuzz-build needs go-fuzz-dep on the module graph (resolved from the cache offline).
go get github.com/dvyukov/go-fuzz/go-fuzz-dep

BIN_DIR="$SRC/mayhem/build-out/bin"   # not /mayhem/<t>: upstream has dirs like /mayhem/format
mkdir -p "$SRC/mayhem/build-out" "$BIN_DIR"
LSAN_O="$SRC/mayhem/build-out/lsan_off.o"
$CXX $SANITIZER_FLAGS $GO_DEBUG_FLAGS -c "$SRC/mayhem/lsan_off.cc" -o "$LSAN_O"
FIRST_O="$SRC/mayhem/build-out/dwarf_first.o"
$CC $GO_DEBUG_FLAGS -c "$SRC/mayhem/dwarf_first.c" -o "$FIRST_O"
SHIM_O="$SRC/mayhem/build-out/go_runtime_ready.o"
$CC $GO_DEBUG_FLAGS -c "$SRC/mayhem/go_runtime_ready.c" -o "$SHIM_O"

# target name : harness function
TARGETS="parse:FuzzParse check:FuzzCheck parse_entry:FuzzParseEntry format:FuzzFormat ccf_decode:FuzzCCFDecode json_decode:FuzzJSONDecode type_id:FuzzTypeID"

for entry in $TARGETS; do
  TARGET="${entry%%:*}"; FUNC="${entry##*:}"
  echo "=== building $TARGET ($FUNC) ==="
  (
    cd "$SRC/mayhem/harness"
    GODEBUG=gotypesalias=1 go-fuzz-build -libfuzzer -func "$FUNC" -o "$SRC/mayhem/build-out/$TARGET.a"
  )
  # Init-ordering shim first (waits for Go's runtime before libFuzzer reads the counters) —
  # unless this go-fuzz-build already exports LLVMFuzzerInitialize (a cgo export wrapper, which
  # does the same wait); then linking the shim too is a duplicate definition.
  SHIM=""
  if ! nm "$SRC/mayhem/build-out/$TARGET.a" 2>/dev/null | grep ' T LLVMFuzzerInitialize$' >/dev/null; then
    SHIM="$SHIM_O"
  fi
  $CXX $SANITIZER_FLAGS $LIB_FUZZING_ENGINE $GO_DEBUG_FLAGS "$FIRST_O" $SHIM "$LSAN_O" \
      "$SRC/mayhem/build-out/$TARGET.a" -o "$BIN_DIR/$TARGET"
  nm "$BIN_DIR/$TARGET" | grep ' T LLVMFuzzerInitialize$' >/dev/null \
    || { echo "build.sh: LLVMFuzzerInitialize shim missing from $BIN_DIR/$TARGET" >&2; exit 1; }
  echo "built $BIN_DIR/$TARGET"
done

# The project's own tests, built with NORMAL flags (no sanitizers); test.sh only RUNS them.
mkdir -p "$SRC/mayhem/build-out/tests"
# Same package set as upstream's `make test` (TEST_PKGS): everything except /cmd, /analysis, /tools.
: > "$SRC/mayhem/build-out/tests/pkgs.txt"
MODPATH="$(cd "$SRC" && go list -m)"
for full in $(cd "$SRC" && go list ./... | grep -Ev '/cmd|/analysis|/tools'); do
  pkg="${full#"$MODPATH"}"; pkg="${pkg#/}"; [ -n "$pkg" ] || pkg="."
  name="$(echo "$pkg" | tr / _)"
  (cd "$SRC/$pkg" && go test -c -o "$SRC/mayhem/build-out/tests/$name.test" .) || exit 1
  # a package without test files writes no binary
  [ -x "$SRC/mayhem/build-out/tests/$name.test" ] && echo "$pkg" >> "$SRC/mayhem/build-out/tests/pkgs.txt"
done
echo "build.sh complete"
