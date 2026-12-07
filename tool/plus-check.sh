#!/bin/bash
# Moonfin+: fast check before pushing (runs on the home server, ~1-2 min instead of a 15-min GitHub build).
# Analyzes the Dart files changed vs origin/plus plus uncommitted ones. Flutter 3.47.9 (same as CI) lives in /data/flutter.
# Usage: tool/plus-check.sh [files...]     exit 1 on any error (warnings/infos are shown but don't fail).
set -euo pipefail
cd "$(dirname "$0")/.."
export PUB_CACHE=/data/flutter/pub-cache FLUTTER_SUPPRESS_ANALYTICS=true
F=/data/flutter/flutter/bin/flutter
if [ $# -eq 0 ]; then
  git fetch -q origin plus:refs/remotes/origin/plus || true
  mapfile -t files < <( { git diff --name-only origin/plus -- '*.dart'; git diff --name-only -- '*.dart'; } \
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
