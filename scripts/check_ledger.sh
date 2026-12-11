#!/usr/bin/env bash

failures=0

check_structure() {
    local dir
    for dir in batches scripts tests/sample_batches; do
        if [[ -d "$dir" ]]; then
            echo "[PASS] Directory exists: $dir"
        else
            echo "[FAIL] Missing directory: $dir" >&2
            failures=$((failures + 1))
        fi
    done

    if [[ -f "tests/expected_output.txt" ]]; then
        echo "[PASS] File exists: tests/expected_output.txt"
    else
        echo "[FAIL] Missing file: tests/expected_output.txt" >&2
        failures=$((failures + 1))
    fi
}

check_scripts() {
    local script first_line
    local found=0

    for script in scripts/*.sh; do
        if [[ ! -f "$script" ]]; then
            break
        fi
        found=$((found + 1))

        first_line=$(head -n 1 "$script")
        if [[ "$first_line" == "#!/usr/bin/env bash" || "$first_line" == "#!/bin/bash" ]]; then
            echo "[PASS] $script has a valid shebang"
        else
            echo "[FAIL] $script is missing a valid shebang" >&2
            failures=$((failures + 1))
        fi

        if [[ -x "$script" ]]; then
            echo "[PASS] $script is executable"
        else
            echo "[FAIL] $script is not executable" >&2
            failures=$((failures + 1))
        fi

        if bash -n "$script"; then
            echo "[PASS] $script passes syntax check"
        else
            echo "[FAIL] $script has a syntax error" >&2
            failures=$((failures + 1))
        fi
    done

    if (( found == 0 )); then
        echo "[FAIL] No shell scripts found in scripts/" >&2
        failures=$((failures + 1))
    fi
}

check_secrets() {
    local matches
    matches=$(grep -rnE --exclude="check_ledger.sh" 'CARD_NUMBER=|CVV=|SECRET_KEY=' batches/ scripts/ 2>/dev/null)

    if [[ -n "$matches" ]]; then
        echo "[FAIL] Possible secret found in batches/ or scripts/" >&2
        echo "$matches" >&2
        failures=$((failures + 1))
    else
        echo "[PASS] No secrets found in batches/ or scripts/"
    fi
}

check_batches() {
    local filepath line_no tx_id category status amount extra
    local local_failures=0

    for filepath in batches/*.csv; do
        if [[ ! -s "$filepath" ]]; then
            echo "[FAIL] $filepath is missing or empty" >&2
            local_failures=$((local_failures + 1))
            continue
        fi

        line_no=0
        while IFS=, read -r tx_id category status amount extra; do
            line_no=$((line_no + 1))
            [[ -z "$tx_id" && -z "$category" && -z "$status" && -z "$amount" ]] && continue

            if [[ -z "$tx_id" || -z "$category" || -n "$extra" ]]; then
                echo "[FAIL] $filepath line $line_no: expected exactly 4 columns" >&2
                local_failures=$((local_failures + 1))
                continue
            fi

            if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
                echo "[FAIL] $filepath line $line_no: invalid status '$status'" >&2
                local_failures=$((local_failures + 1))
            fi

            if [[ ! "$amount" =~ ^[0-9]+$ ]]; then
                echo "[FAIL] $filepath line $line_no: invalid amount '$amount'" >&2
                local_failures=$((local_failures + 1))
            fi
        done < "$filepath"
    done

    if (( local_failures == 0 )); then
        echo "[PASS] All CSV batches match the required schema"
    else
        failures=$((failures + local_failures))
    fi
}

check_functional_test() {
    local output
    if output=$(diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt); then
        echo "[PASS] Generated report matches tests/expected_output.txt"
    else
        echo "[FAIL] Generated report does not match tests/expected_output.txt" >&2
        echo "$output" >&2
        failures=$((failures + 1))
    fi
}
echo "=== Phase 1: Structure ==="
check_structure
echo "=== Phase 2: Script Hygiene and Syntax ==="
check_scripts
echo "=== Phase 3: Secret Scan ==="
check_secrets
echo "=== Phase 4: CSV Schema Validation ==="
check_batches
echo "=== Phase 5: Automated Functional Test ==="
check_functional_test

if (( failures == 0 )); then
    echo "RESULT: ALL CHECKS PASSED!"
    exit 0
else
    echo "RESULT: $failures CHECK(S) FAILED!" >&2
    exit 1
fi
