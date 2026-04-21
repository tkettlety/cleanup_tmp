#!/usr/bin/env bash
#
# cleanup_tmp.sh  —  Delete all *.tmp and 0-byte files under a directory tree
#
# Usage:
#   ./cleanup_tmp.sh            # start in current directory
#   ./cleanup_tmp.sh /path/dir  # start in /path/dir
#
# Options:
#   -n | --dry‑run    Show what would be deleted, but don’t remove anything
#   -h | --help       Print this help
#   -v | --verbose     Also print output to terminal while logging

set -euo pipefail

# ---- Show usage help -------------------------------------------------------
show_help() {
  grep -E '^#( |$)' "${BASH_SOURCE[0]}" | sed 's/^#//'
}

# ---- Helper: convert bytes → human‑readable --------------------------------
human() {
  local bytes=$1
  local unit=(B KB MB GB TB)
  local idx=0
  while (( bytes >= 1024 && idx < ${#unit[@]}-1 )); do
    bytes=$(( bytes / 1024 ))
    (( idx++ ))
  done
  printf "%d %s" "$bytes" "${unit[$idx]}"
}

# ---- Defaults --------------------------------------------------------------
dry_run=false
start_dir="."
verbose=false
LOGFILE="${LOGFILE:-./$(basename "$0" .sh).log}"

# ---- Parse options ---------------------------------------------------------
# Parse options (inside your existing loop)
while [[ $# -gt 0 ]]; do
  case $1 in
    -n|--dry-run)  dry_run=true ;;
    -v|--verbose)  verbose=true ;;
    -h|--help)     show_help; exit 0 ;;
    *)             start_dir=$1 ;;
  esac
  shift
done

# ---- Setup logging ---------------------------------------------------------
if $verbose; then
  exec > >(
    while IFS= read -r line; do
      timestamped="[$(date '+%Y-%m-%d %H:%M:%S')] $line"
      echo "$timestamped" | tee -a "$LOGFILE"
    done
  ) 2>&1
else
  exec > >(
    while IFS= read -r line; do
      printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$line"
    done >> "$LOGFILE"
  ) 2>&1
fi

# ---- Validate starting directory ------------------------------------------
if [[ ! -d $start_dir ]]; then
  echo "Error: '$start_dir' is not a directory" >&2
  exit 1
fi

# ---- Find, count, (maybe) delete ------------------------------------------
echo "Scanning '$start_dir' for *.tmp and 0-byte files…"

deleted_count=0
deleted_bytes=0

if $dry_run; then
  echo "(Dry‑run) Listing matching files:"
else
  echo "Deleting files:"
fi

# NUL‑separated to be safe with weird filenames
while IFS= read -r -d '' file; do
  echo "$file"

  # Get file size cross‑platform (GNU/Linux or macOS/BSD)
  size=$(stat -c %s "$file" 2>/dev/null || stat -f %z "$file")
  (( deleted_bytes += size ))
  (( deleted_count++ ))

  # Actually remove unless dry‑run
  if ! $dry_run; then
    rm -f -- "$file"
  fi
# done < <(find "$start_dir" -type f -name '*.tmp' -print0)
done < <(
  find "$start_dir" -type f \( -name '*.tmp' -o -size 0 \) -print0
)

# ---- Summary ---------------------------------------------------------------
if $dry_run; then
  echo "(Dry‑run) Would delete $deleted_count file(s), total size: $(human "$deleted_bytes")"
else
  echo "Deleted $deleted_count file(s), total size: $(human "$deleted_bytes")"
fi

echo "Done."