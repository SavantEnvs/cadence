#!/usr/bin/env bash
#
# mayhem/test.sh — RUN this repo's OWN functional test suite (already built by mayhem/build.sh).
# exit 0 = pass. EDIT per repo. PATCH-grade oracle: after an agent patches the source, the grader
# rebuilds (build.sh) then runs this. DELETE this file if the repo has no meaningful tests.
#
# IMPORTANT:
#  * Must assert BEHAVIOR/OUTPUT, not just exit status. The oracle has to check asserted values /
#    golden-output diffs / known-answer results — so a PATCH that "fixes" a bug by making the program
#    exit(0) (or any no-op) FAILS here. Running inputs and checking only "exit 0 / didn't crash" is
#    NOT a functional test (it's trivially reward-hackable) — use the project's real assertion suite.
#  * Do NOT build here — mayhem/build.sh already compiled the test suite (with the project's normal
#    flags). This script only RUNS the pre-built tests and reports counts. If the test runner is
#    missing, that's a build.sh bug — fail loudly rather than silently rebuilding.
#  * REQUIRED OUTPUT — a CTRF (https://ctrf.io) summary so Mayhem/the PATCH grader reads the counts:
#      - writes a CTRF JSON report to ${CTRF_REPORT:-$SRC/ctrf-report.json}, and
#      - prints a one-line `CTRF {...}` marker to stdout (same JSON, compact).
#    Only `results.summary` (with tests/passed/failed/pending/skipped/other) is required.
#    Use the emit_ctrf helper below; it computes tests = passed+failed+skipped and sets the exit
#    code (0 iff failed==0). Map your framework's output to passed/failed/skipped.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

SRC="${SRC:-/mayhem}"; cd "$SRC"

# emit_ctrf <tool> <passed> <failed> [skipped] [pending] [other]
# Writes a CTRF report (file + stdout `CTRF {...}` marker) and returns non-zero iff failed>0.
emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

# Run each pre-built Go test binary (every upstream TEST_PKGS package) in its package dir (tests read testdata relative to cwd) and
# count the top-level results. Behavioral: the packages assert parsed ASTs, formatted output and
# encoded bytes against known answers; a neutered binary prints no results and the counts diverge.
passed=0; failed=0; skipped=0
LIST="$SRC/mayhem/build-out/tests/pkgs.txt"
[ -s "$LIST" ] || { echo "missing $LIST (build.sh bug)" >&2; emit_ctrf "go-test" 0 1; exit 1; }
for pkg in $(cat "$LIST"); do
  name="$(echo "$pkg" | tr / _)"
  bin="$SRC/mayhem/build-out/tests/$name.test"
  [ -x "$bin" ] || { echo "missing test binary $bin (build.sh bug)" >&2; emit_ctrf "go-test" 0 1; exit 1; }
  out="$(cd "$SRC/$pkg" && "$bin" -test.v 2>&1)"
  p=$(printf '%s\n' "$out" | grep -c '^--- PASS' || true)
  f=$(printf '%s\n' "$out" | grep -c '^--- FAIL' || true)
  s=$(printf '%s\n' "$out" | grep -c '^--- SKIP' || true)
  echo "$pkg: pass=$p fail=$f skip=$s"
  [ "$f" -gt 0 ] && printf '%s\n' "$out" | grep -E '^(--- FAIL|FAIL|panic)' | head -20
  passed=$((passed+p)); failed=$((failed+f)); skipped=$((skipped+s))
done
[ "$passed" -gt 0 ] || failed=$((failed+1))
emit_ctrf "go-test" "$passed" "$failed" "$skipped"
