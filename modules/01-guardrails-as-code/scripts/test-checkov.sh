#!/usr/bin/env bash

# Harbor & Pine Insurance
# Module 01 - Guardrails as Code
# Checkov Security Regression Test Runner

set -euo pipefail

# Resolve repository and module paths
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODULE_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

CKV_CONFIG="$MODULE_ROOT/.checkov.yml"
TEST_ROOT="$MODULE_ROOT/tests/checkov"

# Security control under test
CHECK_ID="CKV_AZURE_59"
RESOURCE="azurerm_storage_account.test"

# Enforce fail-closed parsing behavior
export CKV_PARSE_ERROR_FAIL=true

echo "Harbor & Pine Insurance"
echo "Checkov Security Regression Testing"
echo "Module root: $MODULE_ROOT"
echo "Configuration: $CKV_CONFIG"
echo "Test root: $TEST_ROOT"
echo "Security check: $CHECK_ID"
echo "Expected resource: $RESOURCE"


# --------------------------------------------------
# Functions
# --------------------------------------------------

fail() {
    echo "[FAIL] $*" >&2
    exit 1
}

pass() {
    echo "[PASS] $*"
}


# --------------------------------------------------
# JSON assertion function
# --------------------------------------------------

assert_json() {
    local report="$1"
    local expression="$2"
    local message="$3"

    if jq -e "$expression" "$report" >/dev/null; then
        pass "$message"
    else
        fail "Assertion failed: $message"
    fi
}


# --------------------------------------------------
# Prerequisite validation
# --------------------------------------------------

echo ""
echo "=== Validating prerequisites ==="

# Verify required dependencies
for command in checkov jq mktemp; do
    command -v "$command" >/dev/null 2>&1 \
        || fail "Required command not found: $command"

    pass "Required command available: $command"
done

# Verify scanner version
EXPECTED_VERSION="3.4.12"
ACTUAL_VERSION="$(checkov --version)"

[[ "$ACTUAL_VERSION" == "$EXPECTED_VERSION" ]] \
    || fail "Unexpected Checkov version: $ACTUAL_VERSION"

pass "Checkov version validated: $ACTUAL_VERSION"

# Verify configuration file
[[ -s "$CKV_CONFIG" ]] \
    || fail "Missing or empty Checkov configuration"

pass "Checkov configuration exists"

# Verify test fixtures
for fixture in compliant noncompliant; do
    [[ -s "$TEST_ROOT/$fixture/storage.tf" ]] \
        || fail "Missing or empty test fixture: $fixture"

    pass "Test fixture exists: $fixture"
done

echo ""
echo "Prerequisite validation completed successfully."


# --------------------------------------------------
# Temporary workspace
# --------------------------------------------------

echo ""
echo "=== Initializing test workspace ==="

WORK_DIR="$(mktemp -d)"

[[ -d "$WORK_DIR" ]] \
    || fail "Unable to create temporary workspace"

cleanup() {
    rm -rf -- "$WORK_DIR"
}

trap cleanup EXIT

pass "Temporary workspace created: $WORK_DIR"


# --------------------------------------------------
# Security regression test execution
# --------------------------------------------------

run_test() {

    local fixture="$1"
    local expected_exit="$2"

    local report="$WORK_DIR/${fixture}.json"
    local error_log="$WORK_DIR/${fixture}.stderr"
    local actual_exit

    echo ""
    echo "=== Executing test: $fixture ==="
    echo "Expected scanner exit code: $expected_exit"

    # Capture the exit code without triggering set -e
    if checkov \
        --config-file "$CKV_CONFIG" \
        --directory "$TEST_ROOT/$fixture" \
        --output json \
        > "$report" 2> "$error_log"; then

        actual_exit=0

    else

        actual_exit=$?

    fi

    echo "Actual scanner exit code: $actual_exit"

    # Validate scanner exit code
    if [[ "$actual_exit" -ne "$expected_exit" ]]; then
        cat "$error_log" >&2
        fail "Unexpected exit code for $fixture"
    fi

    pass "Scanner exit code matches expectation"

    # Verify report exists
    [[ -s "$report" ]] \
        || fail "Missing or empty JSON report: $fixture"

    pass "JSON report generated"

    # Verify report contains a JSON object
    jq -e 'type == "object"' "$report" >/dev/null \
        || fail "Invalid JSON report: $fixture"

    pass "JSON report structure validated"

    # Display scan summary
    echo "Scan summary:"
    jq '.summary' "$report"

# Determine expected security results
    local expected_passed
    local expected_failed
    local expected_result
    local result_array

    case "$fixture" in
        compliant)
            expected_passed=1
            expected_failed=0
            expected_result="PASSED"
            result_array="passed_checks"
            ;;
        noncompliant)
            expected_passed=0
            expected_failed=1
            expected_result="FAILED"
            result_array="failed_checks"
            ;;
        *)
            fail "Unsupported test fixture: $fixture"
            ;;
    esac

    echo ""
    echo "=== Validating scan summary ==="

    assert_json "$report" \
        ".summary.passed == $expected_passed" \
        "Expected passed check count"

    assert_json "$report" \
        ".summary.failed == $expected_failed" \
        "Expected failed check count"

    assert_json "$report" \
        '.summary.skipped == 0' \
        "No skipped checks"

    assert_json "$report" \
        '.summary.parsing_errors == 0' \
        "No parsing errors"

    assert_json "$report" \
        '.summary.resource_count == 1' \
        "Expected resource coverage"

    assert_json "$report" \
        ".summary.checkov_version == \"$EXPECTED_VERSION\"" \
        "Expected scanner version"

    assert_json "$report" \
        '.check_type == "terraform"' \
        "Expected scanning framework"
        
    echo ""
    echo "=== Validating security control ==="

    assert_json "$report" \
        ".results.$result_array | length == 1" \
        "Exactly one expected check result"

    assert_json "$report" \
        ".results.$result_array[0].check_id == \"$CHECK_ID\"" \
        "Expected security check evaluated"

    assert_json "$report" \
        ".results.$result_array[0].resource == \"$RESOURCE\"" \
        "Expected resource evaluated"

    assert_json "$report" \
        ".results.$result_array[0].check_result.result == \"$expected_result\"" \
        "Expected security control result"

    assert_json "$report" \
        ".results.$result_array[0].check_result.evaluated_keys |
         index(\"public_network_access_enabled\") != null" \
        "Expected security property evaluated"

    assert_json "$report" \
        ".results.$result_array[0].file_path == \"/storage.tf\"" \
        "Expected Terraform file evaluated"

    pass "All security assertions passed: $fixture"
}

    # --------------------------------------------------
# Fail-closed parsing regression test
# --------------------------------------------------

test_fail_closed() {

    local fixture_dir="$WORK_DIR/malformed"
    local report="$WORK_DIR/malformed.json"
    local error_log="$WORK_DIR/malformed.stderr"
    local actual_exit

    echo ""
    echo "=== TC-05: Fail-Closed Parsing Test ==="

    mkdir -p "$fixture_dir" \
        || fail "Unable to create malformed fixture directory"

    # Generate intentionally invalid Terraform
    cat > "$fixture_dir/invalid.tf" <<'EOF'
resource "azurerm_storage_account" "invalid" {
    name = [
}
EOF

    pass "Malformed Terraform fixture generated"

    # Execute Checkov with fail-closed behavior enabled
    if CKV_PARSE_ERROR_FAIL=true checkov \
        --config-file "$CKV_CONFIG" \
        --directory "$fixture_dir" \
        --output json \
        > "$report" 2> "$error_log"; then

        actual_exit=0

    else

        actual_exit=$?

    fi

    echo "Expected scanner exit code: 1"
    echo "Actual scanner exit code: $actual_exit"

    if [[ "$actual_exit" -ne 1 ]]; then
        cat "$error_log" >&2
        fail "Checkov did not return expected parsing failure"
    fi

    pass "Expected scanner failure detected"

    [[ -s "$report" ]] \
        || fail "Missing malformed HCL scan report"

    pass "Malformed HCL scan report generated"

    # Normalize summary-only and full JSON reports
    assert_json "$report" \
        '(.summary // .) |
         (.parsing_errors | type == "number") and
         (.parsing_errors >= 1)' \
        "Terraform parsing error confirmed"

    assert_json "$report" \
        '(.summary // .) | .resource_count == 0' \
        "No resources incorrectly reported as evaluated"

    assert_json "$report" \
        "(.summary // .) |
         .checkov_version == \"$EXPECTED_VERSION\"" \
        "Expected scanner version"

    echo "Scan summary:"
    jq '.summary // .' "$report"

    pass "Fail-closed parsing regression test passed"
}

# --------------------------------------------------
# Test suite
# --------------------------------------------------

echo ""
echo "=== Starting security regression test suite ==="

run_test "noncompliant" 1
run_test "compliant" 0
test_fail_closed

echo ""
echo "=========================================="
echo "SECURITY REGRESSION TEST RESULTS"
echo "=========================================="
echo "Control: C-02"
echo "Check: $CHECK_ID"
echo "Scanner safeguard: Fail-Closed Parsing"
echo "Test cases executed: 3"
echo "Test cases passed: 3"
echo "Test cases failed: 0"
echo "Overall result: PASS"
echo "=========================================="