#!/usr/bin/env bash
# The one local check worth running before every push.
#
# There is no Flutter SDK in the Termux checkout, so `flutter analyze` and
# `flutter test` cannot run here — but two of the three things CI's format step
# enforces *can* be checked locally, and both have bitten this repo:
#
#   1. `dart format` also parses the files, so a syntax error (a bad `sed` range,
#      a half-applied edit) shows up here first — **if the exit code is checked**.
#      Piping it into `tail` hides exactly that, which is how a broken file once
#      reached CI.
#   2. `lines_longer_than_80_chars` is an analyzer rule that `dart format` does
#      not fix for comments, so a doc line can pass the formatter and still fail
#      the build.
#
# Usage: ./tool/preflight.sh
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v dart >/dev/null 2>&1; then
  echo "preflight: dart is not on PATH" >&2
  exit 1
fi

# Formatting (and, with it, parsing). --set-exit-if-changed makes a real failure
# a failure instead of a line in the output nobody reads. The unresolved
# `very_good_analysis` include is expected in this checkout (no `pub get`), so
# its per-file warnings are filtered — a parse error still prints.
fmt_out=$(dart format --output=none --set-exit-if-changed lib test 2>&1) || {
  echo "$fmt_out" \
    | grep -v -e 'Package resolution error' -e 'very_good_analysis' >&2 || true
  echo "preflight: dart format failed (a parse error or unformatted code)" >&2
  echo "           run: dart format lib test" >&2
  exit 1
}

# The analyzer's 80-character rule, counted in characters (UTF-8 aware).
long=$(grep -RInE '.{81,}' lib test --include='*.dart' || true)
if [ -n "$long" ]; then
  echo "preflight: lines longer than 80 characters:" >&2
  echo "$long" >&2
  exit 1
fi

echo "preflight: ok"