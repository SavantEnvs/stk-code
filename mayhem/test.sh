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
: "${MAYHEM_JOBS:=$(nproc)}"   # build parallelism; env-overridable, falls back to nproc (use -j"$MAYHEM_JOBS")
cd "$SRC"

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

# RUN the known-answer selftest that mayhem/build.sh linked against a normal-flags STK build and compare
# each observed value to its expected one. (STK ships no unit tests of its own.)
[ -x /mayhem/stk_selftest ] || { echo "missing /mayhem/stk_selftest: build.sh did not produce it" >&2; emit_ctrf "stk-kat" 0 1 0; exit 1; }
OUT=$(/mayhem/stk_selftest 2>&1) || true

passed=0 failed=0
check() {  # <name> <expected line>
  if printf '%s\n' "$OUT" | grep -qxF -- "$2"; then passed=$((passed + 1))
  else failed=$((failed + 1)); echo "FAIL $1: expected '$2'" >&2; fi
}

check net.type        "KAT net.type 5 sync 1"
check net.u32         "KAT net.u32 0x12345678"
check net.i24         "KAT net.i24 -65536"
check net.float       "KAT net.float 1.000"
check net.u64         "KAT net.u64 0x0000000001020304"
check net.remaining   "KAT net.remaining 4"
check net.enc.size    "KAT net.enc.size 5"
check net.dec         "KAT net.dec kart used 5"
check net.s16         "KAT net.s16 len 4 consumed 18"
check net.truncated   "KAT net.truncated_throws 1"
check xml.root        "KAT xml.root root children 2"
check xml.attrs       "KAT xml.attrs a=5 f=1.50 b=1 s=hi"
check xml.vec         "KAT xml.vec 1.0 2.0 3.0"
check xml.child       "KAT xml.child1 y leaf.id=7"
check xml.missing     "KAT xml.missing_attr 0"
check po.hello        "KAT po.hello Bonjour"
check po.ctxt         "KAT po.ctxt Ouvrir"
check po.plural1      "KAT po.plural1 fichier"
check po.plural5      "KAT po.plural5 fichiers"
check po.untranslated "KAT po.untranslated Missing"
check po.utf8         "KAT po.utf8 Café len 5"

emit_ctrf "stk-kat" "$passed" "$failed" 0
