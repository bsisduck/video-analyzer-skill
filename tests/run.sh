#!/usr/bin/env bash
# Run every tests/test_*.sh. Exits non-zero if any test fails.
# Usage: bash tests/run.sh

set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FAILED=0

for TEST in "$TESTS_DIR"/test_*.sh; do
    NAME="$(basename "$TEST")"
    if bash "$TEST"; then
        echo "PASS: $NAME"
    else
        echo "FAIL: $NAME"
        FAILED=$((FAILED + 1))
    fi
done

if [[ "$FAILED" -gt 0 ]]; then
    echo "$FAILED test(s) failed"
    exit 1
fi
echo "All tests passed"
