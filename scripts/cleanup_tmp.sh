#!/usr/bin/env bash
#
# cleanup_tmp.sh - Delete all *.tmp and 0-byte files under a directory tree
#
# Usage:
#   ./cleanup_tmp.sh [OPTIONS] [DIRECTORY]
#
# Options:
#   -n, --dry-run   Show what would be deleted, but do not remove anything
#   -v, --verbose   Print additional progress details to the terminal
#   -h, --help      Print this help

set -euo pipefail

readonly SCRIPT_NAME="$(basename "$0")"
readonly SCRIPT_BASENAME="${SCRIPT_NAME%.sh}"
readonly DEFAULT_START_DIR="."
readonly DEFAULT_TIMESTAMP_FORMAT="+%Y-%m-%d %H:%M:%S"
readonly DEFAULT_LOGFILE="./${SCRIPT_BASENAME}.log"
readonly EXIT_INVALID_USAGE=2
readonly EXIT_INVALID_DIR=3

dry_run=false
verbose=false
start_dir="$DEFAULT_START_DIR"
LOGFILE="${LOGFILE:-$DEFAULT_LOGFILE}"

show_help() {
  cat <<EOF
Usage:
  ./$SCRIPT_NAME [OPTIONS] [DIRECTORY]

Delete *.tmp files and zero-byte files under a directory tree.

Options:
  -n, --dry-run   Show what would be deleted, but do not remove anything
  -v, --verbose   Print additional progress details to the terminal
  -h, --help      Print this help
EOF
}

timestamp() {
  date "$DEFAULT_TIMESTAMP_FORMAT"
}

log_line() {
  local message=$1
  printf '[%s] %s\n' "$(timestamp)" "$message" >> "$LOGFILE"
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
  local positional=()

  while [[ $# -gt 0 ]]; do
    case $1 in
      -n|--dry-run)
        dry_run=true
        ;;
      -v|--verbose)
        verbose=true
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
  : > "$LOGFILE"
  log_verbose "Using logfile: $LOGFILE"
}

find_matching_files() {
  # `find -size 0` works on both GNU find and BSD/macOS find.
  find "$start_dir" -type f \( -name '*.tmp' -o -size 0 \) -print0
}

get_file_size() {
  local file=$1

  if stat -c %s "$file" >/dev/null 2>&1; then
    stat -c %s "$file"
  else
    stat -f %z "$file"
  fi
}

delete_file() {
  local file=$1

  if $dry_run; then
    log_info "$file"
    return 0
  fi

  rm -f -- "$file"
  log_info "$file"
}

print_summary() {
  local deleted_count=$1
  local deleted_bytes=$2

  if $dry_run; then
    log_info "(Dry-run) Would delete $deleted_count file(s), total size: $(human "$deleted_bytes")"
  else
    log_info "Deleted $deleted_count file(s), total size: $(human "$deleted_bytes")"
  fi

  log_info "Done."
}

main() {
  local deleted_count=0
  local deleted_bytes=0
  local file
  local size

  parse_args "$@"
  setup_logging
  validate_start_dir

  log_info "Scanning '$start_dir' for *.tmp and 0-byte files..."

  if $dry_run; then
    log_info "(Dry-run) Listing matching files:"
  else
    log_info "Deleting files:"
  fi

  while IFS= read -r -d '' file; do
    size=$(get_file_size "$file")
    deleted_bytes=$(( deleted_bytes + size ))
    deleted_count=$(( deleted_count + 1 ))
    delete_file "$file"
  done < <(find_matching_files)

  print_summary "$deleted_count" "$deleted_bytes"
}

main "$@"
