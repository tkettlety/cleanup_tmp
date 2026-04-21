#!/usr/bin/env bats

# Each test gets a fresh temp tree so filesystem assertions stay isolated and
# easy to reason about months later.
setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  SCRIPT="$REPO_ROOT/scripts/cleanup_tmp.sh"
  TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cleanup_tmp_test.XXXXXX")"
  LOGFILE="$TEST_DIR/test.log"
}

teardown() {
  # Tests intentionally create nested directories and removable noise files, so a
  # recursive cleanup keeps teardown robust as fixtures evolve.
  rm -rf "$TEST_DIR"
}

@test "--help prints usage" {
  # This protects the public CLI contract: if someone changes behavior but forgets
  # the help text, the mismatch is caught immediately.
  run "$SCRIPT" --help

  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage:"* ]]
  [[ "$output" == *"--dry-run"* ]]
  [[ "$output" == *"--log-file PATH"* ]]
  [[ "$output" == *"effectively empty directories"* ]]
}

@test "default invocation scans current directory" {
  # Running from inside the target directory is the no-argument UX we want to
  # preserve, so this verifies the default `.` start path and cwd logfile path.
  touch "$TEST_DIR/a.tmp"
  DEFAULT_LOGFILE="$TEST_DIR/cleanup_tmp.log"

  pushd "$TEST_DIR" >/dev/null
  run "$SCRIPT"
  popd >/dev/null

  [ "$status" -eq 0 ]
  [ ! -e "$TEST_DIR/a.tmp" ]
  [ -f "$DEFAULT_LOGFILE" ]
  [[ "$output" == *"Scanning '.'"* ]]
}

@test "explicit directory argument works" {
  # The positional directory argument should remain the simplest explicit entry
  # point for automation and shell aliases.
  touch "$TEST_DIR/target.tmp"

  run "$SCRIPT" --log-file "$LOGFILE" "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ ! -e "$TEST_DIR/target.tmp" ]
  [[ "$output" == *"$TEST_DIR/target.tmp"* ]]
}

@test "--dry-run reports matches without deleting files" {
  # Dry-run should exercise both cleanup phases while leaving the filesystem
  # untouched, so we assert on output and on-disk state together.
  touch "$TEST_DIR/keep.tmp"
  mkdir "$TEST_DIR/empty-dir"

  run "$SCRIPT" --log-file "$LOGFILE" --dry-run "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ -e "$TEST_DIR/keep.tmp" ]
  [ -d "$TEST_DIR/empty-dir" ]
  [[ "$output" == *"(Dry-run) Listing matching files:"* ]]
  [[ "$output" == *"(Dry-run) Listing empty directories:"* ]]
  [[ "$output" == *"(Dry-run) Would delete 1 file(s) and 1 directory"* ]]
}

@test "normal mode deletes .tmp files" {
  # Basic regression guard for the original feature set.
  printf 'content' > "$TEST_DIR/file.tmp"

  run "$SCRIPT" --log-file "$LOGFILE" "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ ! -e "$TEST_DIR/file.tmp" ]
}

@test "normal mode deletes zero-byte files with non-.tmp names" {
  # Zero-byte deletion is independent of filename extension.
  : > "$TEST_DIR/empty.log"

  run "$SCRIPT" --log-file "$LOGFILE" "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ ! -e "$TEST_DIR/empty.log" ]
}

@test "non-matching files are preserved" {
  # A destructive cleanup script needs a preservation test to prove the matcher
  # is still selective.
  printf 'content' > "$TEST_DIR/keep.txt"

  run "$SCRIPT" --log-file "$LOGFILE" "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ -e "$TEST_DIR/keep.txt" ]
}

@test "filenames with spaces are handled correctly" {
  # This specifically protects the NUL-delimited `find`/`read` plumbing.
  touch "$TEST_DIR/file with spaces.tmp"

  run "$SCRIPT" --log-file "$LOGFILE" "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ ! -e "$TEST_DIR/file with spaces.tmp" ]
}

@test "invalid directory exits non-zero" {
  # Exit codes matter for automation, so invalid input gets its own assertion.
  run "$SCRIPT" --log-file "$LOGFILE" "$TEST_DIR/does-not-exist"

  [ "$status" -eq 3 ]
  [[ "$output" == *"is not a directory"* ]]
}

@test "unknown flag exits non-zero" {
  # Argument parsing should fail loudly rather than silently ignoring typos.
  run "$SCRIPT" --log-file "$LOGFILE" --wat

  [ "$status" -eq 2 ]
  [[ "$output" == *"Unknown option: --wat"* ]]
}

@test "--log-file without a value exits non-zero" {
  # Missing option values should be rejected through the same invalid-usage path
  # as other CLI mistakes.
  run "$SCRIPT" --log-file

  [ "$status" -eq 2 ]
  [[ "$output" == *"Option --log-file requires a path argument"* ]]
}

@test "summary shows correct file count" {
  # The summary now reports both file and directory totals, so keep one focused
  # test that validates the combined count string.
  touch "$TEST_DIR/a.tmp"
  : > "$TEST_DIR/b.zero"
  mkdir "$TEST_DIR/empty-dir"

  run "$SCRIPT" --log-file "$LOGFILE" --dry-run "$TEST_DIR"

  [ "$status" -eq 0 ]
  [[ "$output" == *"Would delete 2 file(s) and 1 directory"* ]]
}

@test "removes directory that becomes empty after file cleanup" {
  # This is the core two-phase behavior: a directory survives phase 1 only long
  # enough for phase 2 to remove it.
  mkdir "$TEST_DIR/work"
  touch "$TEST_DIR/work/file.tmp"

  run "$SCRIPT" --log-file "$LOGFILE" "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ ! -e "$TEST_DIR/work/file.tmp" ]
  [ ! -d "$TEST_DIR/work" ]
  [[ "$output" == *"$TEST_DIR/work"* ]]
}

@test "dry-run reports empty directories without deleting them" {
  # Directory cleanup needs its own dry-run coverage so future refactors do not
  # accidentally mutate the tree during preview mode.
  mkdir "$TEST_DIR/empty-dir"

  run "$SCRIPT" --log-file "$LOGFILE" --dry-run "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ -d "$TEST_DIR/empty-dir" ]
  [[ "$output" == *"(Dry-run) Listing empty directories:"* ]]
  [[ "$output" == *"$TEST_DIR/empty-dir"* ]]
}

@test "directory containing only .DS_Store is removed" {
  # Finder noise should not block a parent directory from being treated as empty.
  mkdir "$TEST_DIR/mac-noise"
  printf 'noise' > "$TEST_DIR/mac-noise/.DS_Store"

  run "$SCRIPT" --log-file "$LOGFILE" "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ ! -d "$TEST_DIR/mac-noise" ]
}

@test "directory containing only .ipynb_checkpoints is removed" {
  # Jupyter checkpoint directories often contain files, but the container itself
  # is still treated as ignorable noise for emptiness checks.
  mkdir -p "$TEST_DIR/notebook/.ipynb_checkpoints"
  printf 'checkpoint' > "$TEST_DIR/notebook/.ipynb_checkpoints/session.ipynb"

  run "$SCRIPT" --log-file "$LOGFILE" "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ ! -d "$TEST_DIR/notebook" ]
}

@test "directory with real files is preserved even with ignored noise entries" {
  # Ignore rules must not overreach: any real user file keeps the directory.
  mkdir -p "$TEST_DIR/project/.ipynb_checkpoints"
  printf 'data' > "$TEST_DIR/project/keep.txt"
  printf 'noise' > "$TEST_DIR/project/.DS_Store"
  printf 'checkpoint' > "$TEST_DIR/project/.ipynb_checkpoints/session.ipynb"

  run "$SCRIPT" --log-file "$LOGFILE" "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ -d "$TEST_DIR/project" ]
  [ -e "$TEST_DIR/project/keep.txt" ]
}

@test "nested empty directories are removed bottom-up" {
  # This protects the `find -depth` traversal order used by directory cleanup.
  mkdir -p "$TEST_DIR/parent/child"
  touch "$TEST_DIR/parent/child/remove.tmp"

  run "$SCRIPT" --log-file "$LOGFILE" "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ ! -d "$TEST_DIR/parent/child" ]
  [ ! -d "$TEST_DIR/parent" ]
}

@test "logfile is created and contains timestamped entries" {
  # Logging is part of the script's operating model, not just a side effect.
  touch "$TEST_DIR/logged.tmp"

  run "$SCRIPT" --log-file "$LOGFILE" "$TEST_DIR"

  [ "$status" -eq 0 ]
  [ -f "$LOGFILE" ]
  grep -Eq '^\[[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\]' "$LOGFILE"
}

@test "logfile preserves existing content and appends new entries" {
  # Appending keeps run history intact, so old content should survive alongside
  # newly written lines from the current execution.
  printf 'existing log line\n' > "$LOGFILE"
  touch "$TEST_DIR/appended.tmp"

  run "$SCRIPT" --log-file "$LOGFILE" "$TEST_DIR"

  [ "$status" -eq 0 ]
  grep -F "existing log line" "$LOGFILE"
  grep -F "$TEST_DIR/appended.tmp" "$LOGFILE"
}

@test "verbose mode logs while printing to terminal" {
  # Verbose mode should add terminal visibility without changing the log stream.
  touch "$TEST_DIR/verbose.tmp"

  run "$SCRIPT" --log-file "$LOGFILE" --verbose "$TEST_DIR"

  [ "$status" -eq 0 ]
  [[ "$output" == *"Using logfile:"* ]]
  [[ "$output" == *"$TEST_DIR/verbose.tmp"* ]]
  grep -F "Using logfile:" "$LOGFILE"
}
