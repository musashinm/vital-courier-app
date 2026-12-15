# Helpers for the app tests step of scripts/verify.sh, sourced by it and by
# scripts/test-app-test-results.sh. The caller sets destination, derived_data_path and
# test_results_path.

# Prints each failure in a result bundle as "file:line: message" under its test's identifier:
# print_test_failures <result bundle path>
print_test_failures() {
  result_bundle_path=$1
  if [ ! -e "$result_bundle_path" ]; then
    echo "No result bundle was written at $result_bundle_path" >&2
    return 0
  fi
  if ! test_summary_json=$(xcrun xcresulttool get test-results summary --path "$result_bundle_path" --compact); then
    echo "Could not read the test summary; result bundle kept at $result_bundle_path" >&2
    return 0
  fi
  if ! failing_test_identifiers=$(printf '%s\n' "$test_summary_json" |
    jq -r '[(.testFailures // [])[] | .testIdentifierString // empty] | unique[]'); then
    echo "Could not parse the test summary; result bundle kept at $result_bundle_path" >&2
    return 0
  fi
  if [ -z "$failing_test_identifiers" ]; then
    echo "No test failures in the result bundle (a build error or a crash?); it is kept at $result_bundle_path" >&2
    return 0
  fi
  printf '%s\n' "$failing_test_identifiers" | while IFS= read -r failing_test_identifier; do
    echo "--- $failing_test_identifier" >&2
    # Every issue is a node with its message as its name and its own sourceLocation. Warnings,
    # skips, known issues and attachments are skipped with everything under them, and the
    # nodes that only describe an issue are never printed. The summary keeps only the first
    # issue of each test, so it is the fallback.
    failure_lines=
    if test_details_json=$(xcrun xcresulttool get test-results test-details --test-id "$failing_test_identifier" \
      --path "$result_bundle_path" --compact); then
      failure_lines=$(printf '%s\n' "$test_details_json" |
        jq -r 'def issue_lines:
          if (.nodeType | IN("Runtime Warning", "Skip Message", "Expected Failure", "Attachment")) then empty
          else
            (select((.nodeType | IN("Source Code Reference", "Expression", "Test Value")) | not)
              | select((.name | type) == "string" and (.sourceLocation | type) == "object"
                and (.sourceLocation.filePath | type) == "string" and (.sourceLocation.lineNumber | type) == "number")
              | "\(.sourceLocation.filePath):\(.sourceLocation.lineNumber): \(.name)"),
            ((.children // [])[] | issue_lines)
          end;
        (.testRuns // [])[] | issue_lines') || failure_lines=
    fi
    if [ -n "$failure_lines" ]; then
      printf '%s\n' "$failure_lines" >&2
    else
      printf '%s\n' "$test_summary_json" | jq -r --arg test_identifier "$failing_test_identifier" \
        '(.testFailures // [])[] | select(.testIdentifierString == $test_identifier) | .failureText // empty' >&2 ||
        true
    fi
  done
  echo "Result bundle kept at $result_bundle_path" >&2
}

# Runs one test pass with its own result bundle, in a new folder under test_results_path that is
# deleted when the pass succeeds: run_test_pass <label> <xcodebuild arguments...>
run_test_pass() {
  test_pass_label=$1
  shift
  if ! mkdir -p "$test_results_path"; then
    echo "Could not create $test_results_path" >&2
    return 1
  fi
  if ! test_pass_folder=$(mktemp -d "$test_results_path/$test_pass_label-$(date +%Y%m%d-%H%M%S)-XXXXXX"); then
    echo "Could not create a result folder in $test_results_path" >&2
    return 1
  fi
  test_pass_bundle_path="$test_pass_folder/$test_pass_label.xcresult"
  if xcodebuild test -project VitalCourier.xcodeproj -scheme VitalCourier \
    -destination "$destination" -derivedDataPath "$derived_data_path" \
    -resultBundlePath "$test_pass_bundle_path" -quiet "$@"; then
    rm -rf "$test_pass_folder"
  else
    test_pass_status=$?
    print_test_failures "$test_pass_bundle_path" || true
    return "$test_pass_status"
  fi
}

# StoreKit picks the test environment when the app launches, and on a new simulator the test
# configuration only exists after a first SKTestSession run. A small priming run comes first.
run_app_tests() {
  run_test_pass app-tests-priming \
    -only-testing:'VitalCourierTests/TipJarModelTests/loadsAllThreeTiersWithStorePrices()' || return "$?"
  run_test_pass app-tests -only-testing:VitalCourierTests
}
