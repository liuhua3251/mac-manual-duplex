#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Compiling manual-duplex and test helpers..."
swiftc -O "$REPO_DIR/manual-duplex.swift" -o "$TMP/manual-duplex"
swiftc -O "$REPO_DIR/tests/make-fixture.swift" -o "$TMP/make-fixture"
swiftc -O "$REPO_DIR/tests/pagecount.swift" -o "$TMP/pagecount"

TOOL="$TMP/manual-duplex"
PAGECOUNT="$TMP/pagecount"
FIXTURE="$TMP/fixture.pdf"

"$TMP/make-fixture" "$FIXTURE" 37

assert_eq() {
  local expected="$1"
  local actual="$2"
  local label="$3"
  if [[ "$expected" != "$actual" ]]; then
    echo "FAIL: $label (expected='$expected', actual='$actual')" >&2
    exit 1
  fi
  echo "PASS: $label ($actual)"
}

collect_counts() {
  local dir="$1"
  local pattern="$2"
  local counts=()
  while IFS= read -r f; do
    counts+=("$("$PAGECOUNT" "$f")")
  done < <(find "$dir" -maxdepth 1 -name "$pattern" | sort)
  echo "${counts[*]}"
}

# 1. nup=1, sheets=8 on 37 pages -> 6 PDFs; step1: 8 8 3, step2: 8 8 3
OUT1="$TMP/out_nup1"
"$TOOL" "$FIXTURE" --nup 1 --sheets 8 --out "$OUT1" >/dev/null
assert_eq "6" "$(find "$OUT1" -maxdepth 1 -name '*.pdf' | wc -l | tr -d ' ')" "nup1 file count"
assert_eq "8 8 3" "$(collect_counts "$OUT1" '*第1步*')" "nup1 step1 page counts"
assert_eq "8 8 3" "$(collect_counts "$OUT1" '*第2步*')" "nup1 step2 page counts"

# 2. nup=2, sheets=8 on 37 pages -> 4 PDFs; step1: 8 2, step2: 8 2
OUT2="$TMP/out_nup2"
"$TOOL" "$FIXTURE" --nup 2 --sheets 8 --out "$OUT2" >/dev/null
assert_eq "4" "$(find "$OUT2" -maxdepth 1 -name '*.pdf' | wc -l | tr -d ' ')" "nup2 file count"
assert_eq "8 2" "$(collect_counts "$OUT2" '*第1步*')" "nup2 step1 page counts"
assert_eq "8 2" "$(collect_counts "$OUT2" '*第2步*')" "nup2 step2 page counts"

# 3. nup=4, sheets=8 on 37 pages -> 2 PDFs; step1: 5, step2: 5
OUT4="$TMP/out_nup4"
"$TOOL" "$FIXTURE" --nup 4 --sheets 8 --out "$OUT4" >/dev/null
assert_eq "2" "$(find "$OUT4" -maxdepth 1 -name '*.pdf' | wc -l | tr -d ' ')" "nup4 file count"
assert_eq "5" "$(collect_counts "$OUT4" '*第1步*')" "nup4 step1 page counts"
assert_eq "5" "$(collect_counts "$OUT4" '*第2步*')" "nup4 step2 page counts"

# 4. --range 32–35 (en dash), default output dir should contain 第32-35页, 2 PDFs x 2 pages
"$TOOL" "$FIXTURE" --range "32–35" >/dev/null
RANGE_DIR="$(find "$TMP" -maxdepth 1 -type d -name '*第32-35页*' | head -n 1)"
if [[ -z "$RANGE_DIR" ]]; then
  echo "FAIL: range output dir containing '第32-35页' not found" >&2
  exit 1
fi
assert_eq "2" "$(find "$RANGE_DIR" -maxdepth 1 -name '*.pdf' | wc -l | tr -d ' ')" "range en-dash file count"
assert_eq "2" "$(collect_counts "$RANGE_DIR" '*第1步*')" "range step1 page count"
assert_eq "2" "$(collect_counts "$RANGE_DIR" '*第2步*')" "range step2 page count"

# 5. --range 40-45 -> non-zero exit
if "$TOOL" "$FIXTURE" --range 40-45 --out "$TMP/out_oob" >/dev/null 2>&1; then
  echo "FAIL: --range 40-45 should fail" >&2
  exit 1
fi
echo "PASS: --range 40-45 exits non-zero"

# 6. Unknown option --foo -> non-zero exit
if "$TOOL" "$FIXTURE" --foo >/dev/null 2>&1; then
  echo "FAIL: --foo should fail" >&2
  exit 1
fi
echo "PASS: --foo exits non-zero"

# 7. Empty (0-page) PDF -> non-zero exit without crash
EMPTY_PDF="$TMP/empty.pdf"
set +e
"$TMP/make-fixture" "$EMPTY_PDF" 0 --empty
empty_rc=$?
set -e
if [[ "$empty_rc" -eq 0 ]]; then
  set +e
  "$TOOL" "$EMPTY_PDF" --out "$TMP/out_empty" >/dev/null 2>&1
  rc=$?
  set -e
  if [[ "$rc" -eq 0 || "$rc" -eq 132 || "$rc" -eq 134 || "$rc" -eq 139 ]]; then
    echo "FAIL: empty PDF returned unexpected exit code $rc" >&2
    exit 1
  fi
  echo "PASS: empty PDF exits cleanly non-zero (rc=$rc)"
else
  echo "SKIP: PDFKit did not produce an openable 0-page PDF"
fi

# 8. --test DIR -> 2 PDFs
OUT_TEST="$TMP/out_test"
"$TOOL" --test "$OUT_TEST" >/dev/null
assert_eq "2" "$(find "$OUT_TEST" -maxdepth 1 -name '*.pdf' | wc -l | tr -d ' ')" "--test file count"

echo "All smoke tests passed."
