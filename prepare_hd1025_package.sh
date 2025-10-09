#!/usr/bin/env bash
set -euo pipefail

# -----------------------------------------------------------------------------
# BrightSign HD1025 packaging helper
# -----------------------------------------------------------------------------
# This script assembles an offline-ready copy of the Titanic tactile screen web
# app tailored for deployment on BrightSign HD1025 players.  It creates a
# staging directory with the required assets, strips the service worker
# registration that the BrightSign HTML engine does not support, optionally
# downloads the Cinzel font for offline use, and compresses the result into a
# distributable ZIP archive.
# -----------------------------------------------------------------------------

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DIST_DIR="$ROOT_DIR/dist"
STAGING_DIR="$DIST_DIR/hd1025-staging"
ZIP_NAME="titanic-hd1025-package.zip"
ZIP_PATH="$DIST_DIR/$ZIP_NAME"
DOWNLOAD_FONTS=true
FONT_CSS_URL="https://fonts.googleapis.com/css2?family=Cinzel:wght@400;700&display=swap"

usage() {
  cat <<'USAGE'
Usage: ./prepare_hd1025_package.sh [options]

Options:
  --skip-font-download    Do not attempt to fetch Cinzel font files from Google.
  --keep-staging          Leave the staging directory in place after zipping.
  --no-zip                Prepare the staging directory but skip archive creation.
  -h, --help              Show this help message.

The generated archive is written to ./dist/titanic-hd1025-package.zip
USAGE
}

KEEP_STAGING=false
CREATE_ZIP=true

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-font-download)
      DOWNLOAD_FONTS=false
      shift
      ;;
    --keep-staging)
      KEEP_STAGING=true
      shift
      ;;
    --no-zip)
      CREATE_ZIP=false
      KEEP_STAGING=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Error: required command '$1' not found in PATH" >&2
    exit 1
  fi
}

require_command python3
require_command zip

log() {
  printf '[prepare_hd1025] %s\n' "$*"
}

log "Cleaning previous build artefacts"
rm -rf "$STAGING_DIR"
mkdir -p "$STAGING_DIR"
mkdir -p "$DIST_DIR"

copy_tree() {
  local source=$1
  local destination=$2
  if [[ -e "$source" ]]; then
    log "Copying $source"
    cp -a "$source" "$destination"
  fi
}

log "Copying application assets"
copy_tree "$ROOT_DIR/Assets" "$STAGING_DIR/"
copy_tree "$ROOT_DIR/Components" "$STAGING_DIR/"
copy_tree "$ROOT_DIR/css" "$STAGING_DIR/"
copy_tree "$ROOT_DIR/scripts" "$STAGING_DIR/"

log "Copying HTML entry points"
shopt -s nullglob
for html in "$ROOT_DIR"/Page*.html "$ROOT_DIR"/index.html; do
  cp "$html" "$STAGING_DIR/"
  log "  added $(basename "$html")"
done
shopt -u nullglob

if [[ -f "$ROOT_DIR/autorun.brs" ]]; then
  cp "$ROOT_DIR/autorun.brs" "$STAGING_DIR/"
  log "  added autorun.brs"
fi

if [[ -f "$ROOT_DIR/sw-manifest.json" ]]; then
  log "Excluding sw-manifest.json (not supported on BrightSign)"
fi

log "Removing service worker registration from staging/index.html"
python3 - "$STAGING_DIR/index.html" <<'PY_REMOVE_SW'
import sys
from pathlib import Path
index_path = Path(sys.argv[1])
content = index_path.read_text(encoding='utf-8')
marker = 'navigator.serviceWorker.register'
if marker in content:
    blocks_removed = 0
    while marker in content:
        marker_index = content.index(marker)
        script_start = content.rfind('<script', 0, marker_index)
        if script_start == -1:
            break
        script_end = content.find('</script>', marker_index)
        if script_end == -1:
            break
        script_end += len('</script>')
        content = content[:script_start] + content[script_end:]
        blocks_removed += 1
    if blocks_removed:
        index_path.write_text(content, encoding='utf-8')
        print(f"Removed {blocks_removed} service worker block(s)")
    else:
        print("No removable script blocks found", file=sys.stderr)
else:
    print("No service worker registration present")
PY_REMOVE_SW

if grep -q "serviceWorker" "$STAGING_DIR/index.html"; then
  log "warning: service worker reference still detected in staging/index.html"
else
  log "Confirmed service worker registration removed"
fi

FONTS_DIR="$STAGING_DIR/Assets/fonts"

if "$DOWNLOAD_FONTS"; then
  if command -v curl >/dev/null 2>&1; then
    log "Preparing Cinzel font files for offline use"
    mkdir -p "$FONTS_DIR"
    FONT_CSS_TEMP="$DIST_DIR/cinzel-fonts.css"
    if curl -fsSL "$FONT_CSS_URL" -o "$FONT_CSS_TEMP"; then
      mapfile -t FONT_URLS < <(grep -o 'https://[^)]*\.woff2' "$FONT_CSS_TEMP" | sort -u)
      if [[ ${#FONT_URLS[@]} -gt 0 ]]; then
        declare -A FONT_MAP=(
          [400]="Cinzel-Regular.woff2"
          [700]="Cinzel-Bold.woff2"
        )
        for url in "${FONT_URLS[@]}"; do
          weight=$(echo "$url" | grep -o 'wght@[0-9]*' | cut -d'@' -f2)
          filename=${FONT_MAP[$weight]:-"$(basename "${url%%\?*}")"}
          log "  downloading $filename"
          curl -fsSL "$url" -o "$FONTS_DIR/$filename"
        done
        cat >"$STAGING_DIR/css/cinzel-font.css" <<'PY_FONTCSS'
@font-face {
  font-family: 'Cinzel';
  font-weight: 400;
  font-style: normal;
  src: url('../Assets/fonts/Cinzel-Regular.woff2') format('woff2');
  font-display: swap;
}
@font-face {
  font-family: 'Cinzel';
  font-weight: 700;
  font-style: normal;
  src: url('../Assets/fonts/Cinzel-Bold.woff2') format('woff2');
  font-display: swap;
}
PY_FONTCSS
        log "Updating HTML files to use local font stylesheet"
        python3 - "$STAGING_DIR" <<'PY_LOCAL_FONT'
import sys
from pathlib import Path
root = Path(sys.argv[1])
for html in root.glob('*.html'):
    text = html.read_text(encoding='utf-8')
    updated = text.replace(
        'https://fonts.googleapis.com/css2?family=Cinzel:wght@400;700&display=swap',
        './css/cinzel-font.css'
    )
    html.write_text(updated, encoding='utf-8')
PY_LOCAL_FONT
      else
        log "  warning: unable to parse font URLs from Google stylesheet"
      fi
    else
      log "  warning: failed to download Cinzel CSS; fonts not bundled"
    fi
    rm -f "$FONT_CSS_TEMP"
  else
    log "curl not available; skipping font download"
  fi
else
  log "Skipping font download as requested"
fi

log "Writing BrightSign deployment checklist"
cat > "$STAGING_DIR/README-HD1025.txt" <<'README_HD1025'
BrightSign HD1025 deployment package
====================================

Contents were prepared by prepare_hd1025_package.sh.  Copy the files to the
root of an SD card or publish them through BrightAuthor:connected.

Checklist before publishing:
1. Confirm Cinzel font files exist in Assets/fonts. If missing, rerun the script
   without --skip-font-download and with internet access, or add the files
   manually.
2. Load index.html in a desktop Chromium 72 build (or Chrome with --user-agent
   override) to validate layout before transferring to the player.
3. After copying to the player, check the Diagnostic Web Server → Status for
   CPU/memory usage during gallery browsing.
4. Keep sw-manifest.json excluded to avoid service worker errors on device.
README_HD1025

REPORT_PATH="$DIST_DIR/hd1025-package-report.txt"
log "Generating deployment report at $(basename "$REPORT_PATH")"
python3 - "$STAGING_DIR" "$REPORT_PATH" <<'PY_REPORT'
import json
import os
import sys
from collections import Counter
from pathlib import Path

root = Path(sys.argv[1])
report_path = Path(sys.argv[2])

def humanize(num):
    for unit in ("B", "KB", "MB", "GB"):
        if num < 1024 or unit == "GB":
            return f"{num:.2f} {unit}"
        num /= 1024

totals = Counter()
total_bytes = 0
for path in root.rglob('*'):
    if path.is_file():
        total_bytes += path.stat().st_size
        totals[path.suffix.lower() or ''] += 1

html_with_sw = []
for html in root.glob('*.html'):
    try:
        text = html.read_text(encoding='utf-8')
    except UnicodeDecodeError:
        continue
    if 'serviceWorker' in text:
        html_with_sw.append(html.name)

report = {
    "total_files": sum(totals.values()),
    "total_size_bytes": total_bytes,
    "total_size_human": humanize(float(total_bytes)),
    "file_breakdown": dict(sorted(totals.items(), key=lambda item: item[0])),
    "html_with_service_worker": html_with_sw,
}

report_path.write_text(json.dumps(report, indent=2), encoding='utf-8')
print(json.dumps(report, indent=2))
PY_REPORT

if "$CREATE_ZIP"; then
  log "Creating ZIP archive $ZIP_NAME"
  rm -f "$ZIP_PATH"
  (
    cd "$STAGING_DIR"
    zip -qr "$ZIP_PATH" .
  )
  if [[ -f "$ZIP_PATH" ]]; then
    log "Package written to $ZIP_PATH ($(du -h "$ZIP_PATH" | awk '{print $1}'))"
  fi
else
  log "Archive creation skipped (--no-zip)"
fi

if ! "$KEEP_STAGING"; then
  rm -rf "$STAGING_DIR"
  log "Removed staging directory"
else
  log "Staging directory retained at $STAGING_DIR"
fi

log "Done"
