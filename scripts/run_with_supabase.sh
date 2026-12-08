#!/usr/bin/env bash
# Same as run_with_supabase.ps1, for macOS/Linux. Extra args go to flutter run.
set -euo pipefail
cd "$(dirname "$0")/.."
cfg=config/supabase.local.json
[ -f "$cfg" ] || { echo "Missing $cfg (copy config/supabase.example.json)"; exit 1; }
flutter pub get
flutter run --dart-define-from-file="$cfg" "$@"
