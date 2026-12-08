# Runs FamilyVault on Windows (or a connected phone) against the Supabase
# server in config/supabase.local.json.
#   .\scripts\run_with_supabase.ps1                 # Windows desktop
#   .\scripts\run_with_supabase.ps1 -Device <id>    # a phone from `flutter devices`
#   .\scripts\run_with_supabase.ps1 -Apk            # build a release APK instead
param([string]$Device = "windows", [switch]$Apk)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$cfg = Join-Path $root "config\supabase.local.json"
if (-not (Test-Path $cfg)) {
  Write-Error "Missing $cfg. Copy config\supabase.example.json to config\supabase.local.json and fill in the anon key."
}
Push-Location $root
try {
  flutter pub get
  if ($Apk) {
    flutter build apk --release --dart-define-from-file=$cfg
    Write-Host "APK: build\app\outputs\flutter-apk\app-release.apk"
  } else {
    flutter run -d $Device --dart-define-from-file=$cfg
  }
} finally { Pop-Location }
