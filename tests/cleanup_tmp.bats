#!/usr/bin/env bats

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  SCRIPT="$REPO_ROOT/scripts/cleanup_tmp.sh"
  TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cleanup_tmp_test.XXXXXX")"
  LOGFILE="$TEST_DIR/test.log"
}

teardown() {
  rm -rf "$TEST_DIR"
}

@test "--help prints usage" {
  run "$SCRIPT" --help

  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage:"* ]]
  [[ "$output" == *"--dry-run"* ]]
}

@test "default invocation scans current directory" {
  touch "$TEST_DIR/a.tmp"

  pushd "$TEST_DIR" >/dev/null
  run env LOGFILE="$LOGFILE" "$SCRIPT"
  popd >/dev/null

  [ "$status" -eq 0 ]
  [ ! -e "$TEST_DIR/a.tmp" ]
  [[ "$output" == *"Scanning '.'"* ]]
}

@test "explicit directory argument works" {
  touch "$TEST_DIR/target.tmp"

  run env LOGFILE="$LOGFILE" "$SCRIPT" "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ ! -e "$TEST_DIR/target.tmp" ]
  [[ "$output" == *"$TEST_DIR/target.tmp"* ]]
}

@test "--dry-run reports matches without deleting files" {
  touch "$TEST_DIR/keep.tmp"

  run env LOGFILE="$LOGFILE" "$SCRIPT" --dry-run "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ -e "$TEST_DIR/keep.tmp" ]
  [[ "$output" == *"(Dry-run) Listing matching files:"* ]]
  [[ "$output" == *"(Dry-run) Would delete 1 file(s)"* ]]
}

@test "normal mode deletes .tmp files" {
  printf 'content' > "$TEST_DIR/file.tmp"

  run env LOGFILE="$LOGFILE" "$SCRIPT" "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ ! -e "$TEST_DIR/file.tmp" ]
}

@test "normal mode deletes zero-byte files with non-.tmp names" {
  : > "$TEST_DIR/empty.log"

  run env LOGFILE="$LOGFILE" "$SCRIPT" "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ ! -e "$TEST_DIR/empty.log" ]
}

@test "non-matching files are preserved" {
  printf 'content' > "$TEST_DIR/keep.txt"

  run env LOGFILE="$LOGFILE" "$SCRIPT" "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ -e "$TEST_DIR/keep.txt" ]
}

@test "filenames with spaces are handled correctly" {
  touch "$TEST_DIR/file with spaces.tmp"

  run env LOGFILE="$LOGFILE" "$SCRIPT" "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ ! -e "$TEST_DIR/file with spaces.tmp" ]
}

@test "invalid directory exits non-zero" {
  run env LOGFILE="$LOGFILE" "$SCRIPT" "$TEST_DIR/does-not-exist"

  [ "$status" -eq 3 ]
  [[ "$output" == *"is not a directory"* ]]
}

@test "unknown flag exits non-zero" {
  run env LOGFILE="$LOGFILE" "$SCRIPT" --wat

  [ "$status" -eq 2 ]
  [[ "$output" == *"Unknown option: --wat"* ]]
}

@test "summary shows correct file count" {
  touch "$TEST_DIR/a.tmp"
  : > "$TEST_DIR/b.zero"

  run env LOGFILE="$LOGFILE" "$SCRIPT" --dry-run "$TEST_DIR"

  [ "$status" -eq 0 ]
  [[ "$output" == *"Would delete 2 file(s)"* ]]
}

@test "logfile is created and contains timestamped entries" {
  touch "$TEST_DIR/logged.tmp"

  run env LOGFILE="$LOGFILE" "$SCRIPT" "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ -f "$LOGFILE" ]
  grep -Eq '^\[[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\]' "$LOGFILE"
}

@test "verbose mode logs while printing to terminal" {
  touch "$TEST_DIR/verbose.tmp"

  run env LOGFILE="$LOGFILE" "$SCRIPT" --verbose "$TEST_DIR"

  [ "$status" -eq 0 ]
  [[ "$output" == *"Using logfile:"* ]]
  [[ "$output" == *"$TEST_DIR/verbose.tmp"* ]]
  grep -F "Using logfile:" "$LOGFILE"
}
