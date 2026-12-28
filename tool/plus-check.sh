#!/bin/bash
# Moonfin+: fast check before pushing (runs on the home server, ~1-2 min instead of a 15-min GitHub build).
# First test-merges the latest official main (the CI build does that merge). Then analyzes the Dart files changed vs origin/plus plus uncommitted ones. Flutter 3.50.4 (same as CI) lives in /data/flutter/flutter-3.50.4.
# Usage: tool/plus-check.sh [files...]     exit 1 on any error (warnings/infos are shown but don't fail).
set -euo pipefail
cd "$(dirname "$0")/.."
export PUB_CACHE=/data/flutter/pub-cache FLUTTER_SUPPRESS_ANALYTICS=true
F=/data/flutter/flutter-3.50.4/bin/flutter
# The CI build merges the latest official main first; a conflict there fails the whole run. Test that merge here
# (in memory, the working tree is not touched).
if git fetch -q https://github.com/Moonfin-Client/Moonfin-Core.git main 2>/dev/null; then
  if ! conflicts=$(git merge-tree --write-tree --name-only HEAD FETCH_HEAD); then
    echo "MERGE CONFLICT with the official Moonfin main - the GitHub build would fail. Merge it into plus first:"
    echo "$conflicts" | sed -n '2,/^$/p'
    exit 1
  fi
  echo "merge with official main: clean"
else
  echo "warning: could not fetch official main, merge not checked"
fi
if [ $# -eq 0 ]; then
  git fetch -q origin plus:refs/remotes/origin/plus || true
  mapfile -t files < <( { git diff --name-only origin/plus -- '*.dart'; git diff --name-only -- '*.dart'; git ls-files --others --exclude-standard -- '*.dart'; } \
    | grep -v '^lib/l10n/app_localizations' | sort -u | while read -r f; do [ -f "$f" ] && echo "$f"; done)
else
  files=("$@")
fi
[ ${#files[@]} -gt 0 ] || { echo "no changed Dart files"; exit 0; }
[ pubspec.lock -nt .dart_tool/package_config.json ] && $F pub get >/dev/null
echo "checking: ${files[*]}"
out=$($F analyze --no-pub --no-fatal-infos --no-fatal-warnings "${files[@]}" 2>&1) && rc=0 || rc=$?
echo "$out" | grep -E '^\s*(error|warning) •|issues? found|No issues' || true
exit $rc
