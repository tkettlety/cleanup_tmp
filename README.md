# cleanup_tmp

`cleanup_tmp.sh` deletes files ending in `*.tmp` and any zero-byte files found under a directory tree. The script is written in Bash, keeps a timestamped logfile, and supports a dry-run mode for safe inspection before deletion.

## Usage

```bash
./scripts/cleanup_tmp.sh
./scripts/cleanup_tmp.sh /path/to/scan
./scripts/cleanup_tmp.sh --dry-run /path/to/scan
./scripts/cleanup_tmp.sh --verbose /path/to/scan
```

## Options

- `-n`, `--dry-run`: list matching files without deleting them
- `-v`, `--verbose`: print additional progress details while logging
- `-h`, `--help`: print usage information

## Logging

The script writes timestamped log entries to `cleanup_tmp.log` by default. You can override the target path with the `LOGFILE` environment variable:

```bash
LOGFILE=/tmp/cleanup.log ./scripts/cleanup_tmp.sh --dry-run
```

## Behavior

- Scans recursively from the selected start directory
- Deletes files that match `*.tmp`
- Deletes files with size `0`
- Handles filenames safely by using NUL-delimited `find` output
- Uses `find -size 0` and a dedicated `stat` helper for GNU/Linux and macOS/BSD compatibility

## Tests

The test suite uses `bats-core` and lives in `tests/cleanup_tmp.bats`.

Install `bats-core` locally, then run:

```bash
bats tests/cleanup_tmp.bats
make test
```

The tests create their own temporary directories and validate:

- help output
- dry-run behavior
- deletion of `.tmp` files
- deletion of zero-byte files
- preservation of non-matching files
- handling of filenames with spaces
- invalid argument handling
- logfile creation and content
- verbose mode behavior

## Supported environments

The script is intended to work on:

- GNU/Linux with GNU `find` and `stat`
- macOS or BSD environments with BSD `find` and `stat`
