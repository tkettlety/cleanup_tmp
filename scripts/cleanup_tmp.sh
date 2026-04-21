#!/usr/bin/env bash
#
# cleanup_tmp.sh - Delete *.tmp, 0-byte files, and effectively empty directories
#
# Usage:
#   ./cleanup_tmp.sh [OPTIONS] [DIRECTORY]
#
# Options:
#   -n, --dry-run   Show what would be deleted, but do not remove anything
#   --log-file PATH Write logs to PATH instead of ./cleanup_tmp.log
#   -v, --verbose   Print additional progress details to the terminal
#   -h, --help      Print this help

set -euo pipefail

# Keep tunables centralized so behavior stays easy to audit as the script grows.
readonly SCRIPT_NAME="$(basename "$0")"
readonly SCRIPT_BASENAME="${SCRIPT_NAME%.sh}"
readonly DEFAULT_START_DIR="."
readonly DEFAULT_TIMESTAMP_FORMAT="+%Y-%m-%d %H:%M:%S"
readonly DEFAULT_LOGFILE="./${SCRIPT_BASENAME}.log"
# These names are ignored only when deciding whether a directory is "effectively"
# empty. We do not proactively delete them during the file-matching phase.
readonly IGNORED_EMPTY_DIR_FILE=".DS_Store"
readonly IGNORED_EMPTY_DIR_SUBDIR=".ipynb_checkpoints"
readonly EXIT_INVALID_USAGE=2
readonly EXIT_INVALID_DIR=3

# These globals are intentionally simple so the main flow reads like a script:
# parse configuration, scan files, clean directories, then print a summary.
dry_run=false
verbose=false
start_dir="$DEFAULT_START_DIR"
logfile="$DEFAULT_LOGFILE"
deleted_dir_count=0

show_help() {
  cat <<EOF
Usage:
  ./$SCRIPT_NAME [OPTIONS] [DIRECTORY]

Delete *.tmp files, zero-byte files, and effectively empty directories under a directory tree.
Directories containing only .DS_Store files and/or .ipynb_checkpoints directories
are treated as empty.

Options:
  -n, --dry-run   Show what would be deleted, but do not remove anything
  --log-file PATH Write logs to PATH instead of ./cleanup_tmp.log
  -v, --verbose   Print additional progress details to the terminal
  -h, --help      Print this help
EOF
}

timestamp() {
  date "$DEFAULT_TIMESTAMP_FORMAT"
}

log_line() {
  # Keep the selected logfile machine-readable enough for quick grep/debugging later.
  local message=$1
  printf '[%s] %s\n' "$(timestamp)" "$message" >> "$logfile"
}

log_info() {
  local message=$1
  log_line "$message"
  printf '%s\n' "$message"
}

log_error() {
  local message=$1
  log_line "ERROR: $message"
  printf 'Error: %s\n' "$message" >&2
}

log_verbose() {
  local message=$1
  log_line "$message"
  if $verbose; then
    printf '%s\n' "$message"
  fi
}

human() {
  # Summary output is intentionally coarse; integer units are easier to skim in
  # shell output than precise decimal values.
  local bytes=$1
  local unit=(B KB MB GB TB)
  local idx=0

  while (( bytes >= 1024 && idx < ${#unit[@]} - 1 )); do
    bytes=$(( bytes / 1024 ))
    ((idx += 1))
  done

  printf '%d %s' "$bytes" "${unit[$idx]}"
}

parse_args() {
  # Gather positionals first so we can give one clear validation error after
  # parsing flags, instead of interleaving validation with option handling.
  local positional=()

  while [[ $# -gt 0 ]]; do
    case $1 in
      -n|--dry-run)
        dry_run=true
        ;;
      -v|--verbose)
        verbose=true
        ;;
      --log-file)
        if [[ $# -lt 2 ]]; then
          log_error "Option --log-file requires a path argument"
          show_help >&2
          exit "$EXIT_INVALID_USAGE"
        fi
        logfile=$2
        shift
        ;;
      -h|--help)
        show_help
        exit 0
        ;;
      --)
        shift
        while [[ $# -gt 0 ]]; do
          positional+=("$1")
          shift
        done
        break
        ;;
      -*)
        log_error "Unknown option: $1"
        show_help >&2
        exit "$EXIT_INVALID_USAGE"
        ;;
      *)
        positional+=("$1")
        ;;
    esac
    shift
  done

  if (( ${#positional[@]} > 1 )); then
    log_error "Expected at most one directory argument"
    show_help >&2
    exit "$EXIT_INVALID_USAGE"
  fi

  if (( ${#positional[@]} == 1 )); then
    start_dir=${positional[0]}
  fi
}

validate_start_dir() {
  if [[ ! -d $start_dir ]]; then
    log_error "'$start_dir' is not a directory"
    exit "$EXIT_INVALID_DIR"
  fi
}

setup_logging() {
  # Truncate the chosen logfile on each run so every execution has a clean timeline.
  : > "$logfile"
  log_verbose "Using logfile: $logfile"
}

find_matching_files() {
  # `find -size 0` works on both GNU find and BSD/macOS find.
  # `-print0` keeps spaces and unusual characters safe end-to-end.
  find "$start_dir" -type f \( -name '*.tmp' -o -size 0 \) -print0
}

get_file_size() {
  # `stat` flags differ across GNU and BSD/macOS, so probe GNU form first.
  local file=$1

  if stat -c %s "$file" >/dev/null 2>&1; then
    stat -c %s "$file"
  else
    stat -f %z "$file"
  fi
}

delete_file() {
  local file=$1

  # Dry-run uses the same logging path as real deletion so operators can diff
  # intent vs execution without learning two output formats.
  if $dry_run; then
    log_info "$file"
    return 0
  fi

  rm -f -- "$file"
  log_info "$file"
}

find_candidate_directories() {
  # `-depth` is the key to recursive cleanup: children are considered before
  # parents, so a parent can become empty later in the same pass.
  find "$start_dir" -depth -type d ! -path "$start_dir" -print0
}

directory_is_effectively_empty() {
  local dir=$1

  # The prune clauses treat known noise entries as invisible. Anything else that
  # survives the walk means the directory still has real content and must stay.
  if find "$dir" \
    \( -name "$IGNORED_EMPTY_DIR_SUBDIR" -type d \) -prune -o \
    \( -name "$IGNORED_EMPTY_DIR_FILE" -type f \) -prune -o \
    -mindepth 1 -print -quit | grep -q .; then
    return 1
  fi

  return 0
}

delete_directory() {
  local dir=$1

  if $dry_run; then
    log_info "$dir"
    return 0
  fi

  # `rm -rf` is deliberate here: an "effectively empty" directory may still
  # contain ignored noise entries, so `rmdir` would fail even though removal is
  # the desired behavior.
  rm -rf -- "$dir"
  log_info "$dir"
}

cleanup_empty_directories() {
  local dir

  # This counter is shared with the summary, so reset it here instead of relying
  # on global initialization from the top of the file.
  deleted_dir_count=0

  if $dry_run; then
    log_info "(Dry-run) Listing empty directories:"
  else
    log_info "Deleting empty directories:"
  fi

  while IFS= read -r -d '' dir; do
    if directory_is_effectively_empty "$dir"; then
      deleted_dir_count=$(( deleted_dir_count + 1 ))
      delete_directory "$dir"
    fi
  done < <(find_candidate_directories)
}

print_summary() {
  local deleted_file_count=$1
  local deleted_dir_count=$2
  local deleted_bytes=$3

  # Byte totals describe file payload reclaimed; directory size is not included
  # because filesystem directory accounting is platform-specific and noisy.
  if $dry_run; then
    log_info "(Dry-run) Would delete $deleted_file_count file(s) and $deleted_dir_count director$( (( deleted_dir_count == 1 )) && printf 'y' || printf 'ies' ), total size: $(human "$deleted_bytes")"
  else
    log_info "Deleted $deleted_file_count file(s) and $deleted_dir_count director$( (( deleted_dir_count == 1 )) && printf 'y' || printf 'ies' ), total size: $(human "$deleted_bytes")"
  fi

  log_info "Done."
}

main() {
  local deleted_file_count=0
  local deleted_bytes=0
  local file
  local size

  # The script intentionally uses two passes:
  # 1. remove matching files and track reclaimed bytes
  # 2. remove directories that are now effectively empty
  parse_args "$@"
  setup_logging
  validate_start_dir

  log_info "Scanning '$start_dir' for *.tmp files, 0-byte files, and effectively empty directories..."

  if $dry_run; then
    log_info "(Dry-run) Listing matching files:"
  else
    log_info "Deleting files:"
  fi

  while IFS= read -r -d '' file; do
    # Capture size before deletion so the summary can report reclaimed bytes even
    # though the file is gone by the time we print it.
    size=$(get_file_size "$file")
    deleted_bytes=$(( deleted_bytes + size ))
    deleted_file_count=$(( deleted_file_count + 1 ))
    delete_file "$file"
  done < <(find_matching_files)

  cleanup_empty_directories

  print_summary "$deleted_file_count" "$deleted_dir_count" "$deleted_bytes"
}

main "$@"
