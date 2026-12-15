#!/bin/sh
# Tests scripts/lib/app-test-results.sh without a simulator: xcodebuild and xcrun are stubs that
# write and read canned result bundles. Prints one line per case and exits 1 if any case fails.
set -eu
if [ "$#" -ne 0 ]; then
  echo "usage: scripts/test-app-test-results.sh (no arguments)" >&2
  exit 64
fi
cd "$(dirname "$0")/.."
. scripts/lib/app-test-results.sh

work_folder=$(mktemp -d "${TMPDIR:-/tmp}/app-test-results-test.XXXXXX")
trap 'rm -rf "$work_folder"' EXIT
stub_folder="$work_folder/stubs"
fixtures_folder="$work_folder/fixtures"
mkdir -p "$stub_folder" "$fixtures_folder/failures/details" "$fixtures_folder/no-failures" "$fixtures_folder/not-json"

# xcodebuild stub. STUB_PRIMING_STATUS and STUB_FULL_STATUS are the exit codes of the priming pass
# (the one that names loadsAllThreeTiersWithStorePrices) and of the full pass; STUB_BUNDLE names
# the fixture copied to the result bundle path, or "none" to write no bundle. Each call appends
# "priming" or "full" to STUB_CALL_LOG.
cat >"$stub_folder/xcodebuild" <<'STUB'
#!/bin/sh
stub_bundle_path=
stub_status=${STUB_FULL_STATUS:-0}
stub_pass=full
while [ "$#" -gt 0 ]; do
  case $1 in
    -resultBundlePath) stub_bundle_path=$2 ;;
    *loadsAllThreeTiersWithStorePrices*)
      stub_status=${STUB_PRIMING_STATUS:-0}
      stub_pass=priming
      ;;
  esac
  shift
done
echo "$stub_pass" >>"$STUB_CALL_LOG"
if [ "$stub_status" -ne 0 ] && [ "${STUB_BUNDLE:-failures}" = none ]; then
  exit "$stub_status"
fi
if [ "$stub_status" -eq 0 ]; then
  mkdir "$stub_bundle_path" || exit 99
else
  cp -R "$STUB_FIXTURES/${STUB_BUNDLE:-failures}" "$stub_bundle_path" || exit 99
fi
exit "$stub_status"
STUB

# xcrun stub: answers "xcresulttool get test-results summary|test-details" from the bundle's
# summary.json and details/<identifier with / as _>.json. STUB_XCRUN_STATUS makes it fail, and
# STUB_DETAILS_STATUS makes test-details exit with that status after printing its JSON.
cat >"$stub_folder/xcrun" <<'STUB'
#!/bin/sh
if [ "${STUB_XCRUN_STATUS:-0}" -ne 0 ]; then
  echo "xcresulttool: stub failure" >&2
  exit "$STUB_XCRUN_STATUS"
fi
stub_report=$4
shift 4
stub_bundle_path=
stub_test_identifier=
while [ "$#" -gt 0 ]; do
  case $1 in
    --path) stub_bundle_path=$2 ;;
    --test-id) stub_test_identifier=$2 ;;
  esac
  shift
done
case $stub_report in
  summary) cat "$stub_bundle_path/summary.json" ;;
  test-details)
    cat "$stub_bundle_path/details/$(printf '%s' "$stub_test_identifier" | tr / _).json" 2>/dev/null
    exit "${STUB_DETAILS_STATUS:-0}"
    ;;
  *) exit 64 ;;
esac
STUB
# date stub: prints STUB_FROZEN_DATE when it is set, so two calls land in the same second.
cat >"$stub_folder/date" <<'STUB'
#!/bin/sh
if [ -n "${STUB_FROZEN_DATE:-}" ]; then
  echo "$STUB_FROZEN_DATE"
  exit 0
fi
exec /bin/date "$@"
STUB
# mktemp stub: fails when STUB_MKTEMP_FAILS is set.
cat >"$stub_folder/mktemp" <<'STUB'
#!/bin/sh
if [ -n "${STUB_MKTEMP_FAILS:-}" ]; then
  exit 1
fi
exec /usr/bin/mktemp "$@"
STUB
chmod +x "$stub_folder/xcodebuild" "$stub_folder/xcrun" "$stub_folder/date" "$stub_folder/mktemp"

# Trimmed from a real Xcode 27.3 bundle: the summary keeps only the first issue of each test.
cat >"$fixtures_folder/failures/summary.json" <<'JSON'
{"result":"Failed","failedTests":2,"testFailures":[
{"testIdentifierString":"AppLinksTests/privacyPolicyOpensThePageInTheAppLanguage()","failureText":"Expectation failed: english"},
{"testIdentifierString":"HomeSummaryTextTests/summaryCopyMatchesTheDesign()","failureText":"Expectation failed: Bool(false)"}]}
JSON
cat >"$fixtures_folder/failures/details/AppLinksTests_privacyPolicyOpensThePageInTheAppLanguage().json" <<'JSON'
{"testIdentifier":"AppLinksTests/privacyPolicyOpensThePageInTheAppLanguage()","testRuns":[{"nodeType":"Test Plan Configuration","name":"Test Scheme Action","children":[
{"nodeType":"Test Case Run","name":"Expectation failed: english","sourceLocation":{"filePath":"/repo/AppTests/AppLinksTests.swift","lineNumber":8},"children":[
{"nodeType":"Expression","name":"an expression","sourceLocation":{"filePath":"/repo/AppTests/AppLinksTests.swift","lineNumber":8},"children":[
{"nodeType":"Test Value","name":"a test value","sourceLocation":{"filePath":"/repo/AppTests/AppLinksTests.swift","lineNumber":8}}]},
{"nodeType":"Source Code Reference","name":"AppLinksTests.privacyPolicyOpensThePageInTheAppLanguage()","sourceLocation":{"filePath":"/repo/AppTests/AppLinksTests.swift","lineNumber":8}}]},
{"nodeType":"Test Case Run","name":"Expectation failed: portuguese","sourceLocation":{"filePath":"/repo/AppTests/AppLinksTests.swift","lineNumber":9},"children":[
{"nodeType":"Source Code Reference","name":"AppLinksTests.privacyPolicyOpensThePageInTheAppLanguage()","sourceLocation":{"filePath":"/repo/AppTests/AppLinksTests.swift","lineNumber":9}}]},
{"nodeType":"Runtime Warning","name":"a runtime warning","sourceLocation":{"filePath":"/repo/AppTests/AppLinksTests.swift","lineNumber":10},"children":[
{"nodeType":"Failure Message","name":"a failure inside a runtime warning","sourceLocation":{"filePath":"/repo/AppTests/AppLinksTests.swift","lineNumber":10}}]},
{"nodeType":"Expected Failure","name":"a known issue","sourceLocation":{"filePath":"/repo/AppTests/AppLinksTests.swift","lineNumber":11},"children":[
{"nodeType":"Failure Message","name":"a failure inside a known issue","sourceLocation":{"filePath":"/repo/AppTests/AppLinksTests.swift","lineNumber":11}}]},
{"nodeType":"Skip Message","name":"a skip message","sourceLocation":{"filePath":"/repo/AppTests/AppLinksTests.swift","lineNumber":13},"children":[
{"nodeType":"Failure Message","name":"a failure inside a skip","sourceLocation":{"filePath":"/repo/AppTests/AppLinksTests.swift","lineNumber":13}}]},
{"nodeType":"Attachment","name":"an attachment","sourceLocation":{"filePath":"/repo/AppTests/AppLinksTests.swift","lineNumber":12}}]}]}
JSON
# No details file for the second test: the printer falls back to the summary's failureText.
printf '%s\n' '{"result":"unknown","failedTests":0,"testFailures":[]}' >"$fixtures_folder/no-failures/summary.json"
printf '%s\n' 'not json' >"$fixtures_folder/not-json/summary.json"

failed_case_count=0
case_output="$work_folder/output.txt"
call_log="$work_folder/calls.txt"

# Runs run_app_tests the way verify.sh does, with the stubs first on PATH:
# run_case <name> <expected status> <expected output line...>, with STUB_* set by set_stubs,
# expected_calls set to the xcodebuild passes in order ("priming full") and forbidden_texts to
# space-separated words that must not be printed. A non-empty inherited_pass_status is set as
# test_pass_status before the run, like a value left over in the calling shell.
run_case() {
  case_name=$1
  expected_status=$2
  shift 2
  case_status=0
  : >"$call_log"
  (
    PATH="$stub_folder:$PATH" STUB_FIXTURES="$fixtures_folder" STUB_CALL_LOG="$call_log"
    export PATH STUB_FIXTURES STUB_CALL_LOG
    unset test_pass_status
    run_app_tests_status=0
    if [ -n "$inherited_pass_status" ]; then
      test_pass_status=$inherited_pass_status
    fi
    # Like verify.sh's run_step, call it from a condition, where set -e is off, and print where
    # control lands so a shell that aborts inside the helper is caught.
    run_app_tests || run_app_tests_status=$?
    echo "run_app_tests returned ${run_app_tests_status:-0}"
    exit "${run_app_tests_status:-0}"
  ) >"$case_output" 2>&1 || case_status=$?
  case_problems=
  if [ "$case_status" -ne "$expected_status" ]; then
    case_problems="exit $case_status, expected $expected_status"
  fi
  case_calls=$(tr '\n' ' ' <"$call_log" | sed 's/ $//')
  if [ "$case_calls" != "$expected_calls" ]; then
    case_problems="${case_problems:+$case_problems; }xcodebuild calls '$case_calls', expected '$expected_calls'"
  fi
  for forbidden_text in $forbidden_texts; do
    if grep -qF -- "$forbidden_text" "$case_output"; then
      case_problems="${case_problems:+$case_problems; }printed '$forbidden_text'"
    fi
  done
  for expected_line in "$@"; do
    if ! grep -qxF -- "$expected_line" "$case_output"; then
      case_problems="${case_problems:+$case_problems; }missing line: $expected_line"
    fi
  done
  if [ -z "$case_problems" ]; then
    echo "ok   $case_name"
  else
    echo "FAIL $case_name: $case_problems"
    sed 's/^/     | /' "$case_output"
    failed_case_count=$((failed_case_count + 1))
  fi
}

# Counts the result bundles kept under test_results_path.
kept_bundle_count() {
  find "$test_results_path" -name '*.xcresult' -prune 2>/dev/null | wc -l | tr -d ' '
}

# Checks a count: check_count <name> <actual> <expected>
check_count() {
  if [ "$2" -eq "$3" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1: $2, expected $3"
    failed_case_count=$((failed_case_count + 1))
  fi
}

# Checks that the entries directly under test_results_path are exactly the given names, one per
# line, sorted: check_results_entries <name> <expected entries>
check_results_entries() {
  actual_entries=$(ls -A "$test_results_path")
  if [ "$actual_entries" = "$2" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1: found '$actual_entries', expected '$2'"
    failed_case_count=$((failed_case_count + 1))
  fi
}

# Checks the diagnostic block of the last case, from its first "---" line up to the "Result bundle
# kept at" line, against the expected text line for line: check_diagnostic_block <name> <expected>
check_diagnostic_block() {
  actual_block=$(sed -n '/^--- /,/^Result bundle kept at /{/^Result bundle kept at /!p;}' "$case_output")
  if [ "$actual_block" = "$2" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1"
    printf '%s\n' "$actual_block" | sed 's/^/     | /'
    failed_case_count=$((failed_case_count + 1))
  fi
}

# Sets the stubs for the next case: set_stubs <priming status> <full status> <bundle> <xcrun status>
# <expected xcodebuild passes>. Plain assignments, since a prefix assignment on a function call
# stays set in sh.
set_stubs() {
  STUB_PRIMING_STATUS=$1 STUB_FULL_STATUS=$2 STUB_BUNDLE=$3 STUB_XCRUN_STATUS=$4
  export STUB_PRIMING_STATUS STUB_FULL_STATUS STUB_BUNDLE STUB_XCRUN_STATUS
  expected_calls=$5
  forbidden_texts=
  inherited_pass_status=
  STUB_DETAILS_STATUS=0 STUB_MKTEMP_FAILS=
  export STUB_DETAILS_STATUS STUB_MKTEMP_FAILS
}

destination=stub
derived_data_path="$work_folder/DerivedData"
test_results_path="$work_folder/TestResults"
mkdir -p "$test_results_path/app-tests-20260101-000000-older"
mkdir "$test_results_path/app-tests-20260101-000000-older/app-tests.xcresult"

set_stubs 0 0 failures 0 "priming full"
run_case "both passes succeed" 0
check_results_entries "a passing run deletes its folders and keeps older ones" \
  "app-tests-20260101-000000-older"
if [ -d "$test_results_path/app-tests-20260101-000000-older/app-tests.xcresult" ]; then
  echo "ok   the older bundle is the one that survived"
else
  echo "FAIL the older bundle is the one that survived: it was deleted"
  failed_case_count=$((failed_case_count + 1))
fi

set_stubs 0 65 failures 0 "priming full"
forbidden_texts="warning known skip attachment expression value AppLinksTests.privacyPolicyOpensThePageInTheAppLanguage()"
run_case "the full pass fails after priming" 65 \
  "--- AppLinksTests/privacyPolicyOpensThePageInTheAppLanguage()" \
  "/repo/AppTests/AppLinksTests.swift:8: Expectation failed: english" \
  "/repo/AppTests/AppLinksTests.swift:9: Expectation failed: portuguese" \
  "--- HomeSummaryTextTests/summaryCopyMatchesTheDesign()" \
  "Expectation failed: Bool(false)"
check_diagnostic_block "the diagnostics come in order, one message per issue" "--- AppLinksTests/privacyPolicyOpensThePageInTheAppLanguage()
/repo/AppTests/AppLinksTests.swift:8: Expectation failed: english
/repo/AppTests/AppLinksTests.swift:9: Expectation failed: portuguese
--- HomeSummaryTextTests/summaryCopyMatchesTheDesign()
Expectation failed: Bool(false)"
grep '^Result bundle kept at ' "$case_output" | sed 's/^Result bundle kept at //' >"$work_folder/kept.txt"
if [ -d "$(cat "$work_folder/kept.txt")" ]; then
  echo "ok   the printed bundle exists"
else
  echo "FAIL the printed bundle exists: '$(cat "$work_folder/kept.txt")' is not a folder"
  failed_case_count=$((failed_case_count + 1))
fi
check_count "a failing run keeps its bundle" "$(kept_bundle_count)" 2

set_stubs 65 0 failures 0 "priming"
run_case "the priming pass fails and the full pass is skipped" 65 \
  "--- AppLinksTests/privacyPolicyOpensThePageInTheAppLanguage()"
if grep -q '/app-tests-priming-[0-9-]*-[A-Za-z0-9]*/app-tests-priming.xcresult$' "$case_output"; then
  echo "ok   the priming bundle has its own folder"
else
  echo "FAIL the priming bundle has its own folder"
  failed_case_count=$((failed_case_count + 1))
fi

set_stubs 65 0 no-failures 0 "priming"
run_case "an error before testing, with a bundle" 65
grep -q '^No test failures in the result bundle' "$case_output" ||
  { echo "FAIL the no-failures message"; failed_case_count=$((failed_case_count + 1)); }

set_stubs 70 0 none 0 "priming"
run_case "an error before testing, without a bundle" 70
grep -q '^No result bundle was written at ' "$case_output" ||
  { echo "FAIL the no-bundle message"; failed_case_count=$((failed_case_count + 1)); }

set_stubs 65 0 failures 1 "priming"
run_case "xcresulttool fails; xcodebuild's status stays" 65
grep -q '^Could not read the test summary' "$case_output" ||
  { echo "FAIL the unreadable-summary message"; failed_case_count=$((failed_case_count + 1)); }

set_stubs 65 0 not-json 0 "priming"
run_case "the summary isn't JSON; xcodebuild's status stays" 65
grep -q '^Could not parse the test summary' "$case_output" ||
  { echo "FAIL the unparsable-summary message"; failed_case_count=$((failed_case_count + 1)); }

set_stubs 65 0 failures 0 "priming"
STUB_DETAILS_STATUS=70
forbidden_texts="portuguese"
run_case "xcresulttool fails after printing details; the summary text is used" 65 \
  "Expectation failed: english" \
  "Expectation failed: Bool(false)"

set_stubs 0 65 failures 0 ""
(
  PATH="$stub_folder:$PATH" STUB_FIXTURES="$fixtures_folder" STUB_CALL_LOG="$call_log"
  STUB_FROZEN_DATE=20260101-000000
  export PATH STUB_FIXTURES STUB_CALL_LOG STUB_FROZEN_DATE
  run_test_pass same-second -only-testing:x || true
  run_test_pass same-second -only-testing:x || true
) >/dev/null 2>&1
check_count "two passes in the same second get separate folders" \
  "$(find "$test_results_path" -name 'same-second.xcresult' -prune | wc -l | tr -d ' ')" 2

: >"$work_folder/not-a-folder"
test_results_path="$work_folder/not-a-folder/TestResults"
set_stubs 0 0 failures 0 ""
run_case "the results folder can't be created" 1 "Could not create $test_results_path" \
  "run_app_tests returned 1"
set_stubs 0 0 failures 0 ""
inherited_pass_status=0
run_case "the results folder can't be created, with a status of 0 left over" 1 \
  "Could not create $test_results_path" "run_app_tests returned 1"

test_results_path="$work_folder/TestResults"
set_stubs 0 0 failures 0 ""
STUB_MKTEMP_FAILS=1
run_case "the result folder can't be created" 1 "Could not create a result folder in $test_results_path" \
  "run_app_tests returned 1"
set_stubs 0 0 failures 0 ""
STUB_MKTEMP_FAILS=1
inherited_pass_status=0
run_case "the result folder can't be created, with a status of 0 left over" 1 \
  "Could not create a result folder in $test_results_path" "run_app_tests returned 1"

if [ "$failed_case_count" -ne 0 ]; then
  echo "$failed_case_count check(s) failed" >&2
  exit 1
fi
echo "All checks passed."
