#!/usr/bin/env bash
# Fetch the QCF mushaf fonts and Basmala used by the reader.
#
# The Madani mushaf needs one TTF font per page — 604 files, ~208 MB — plus the
# Basmala image. They are too heavy to commit, so they are fetched from the
# public reference repository into gitignored folders:
#
#   assets/fonts/qcf/QCF2001.ttf … QCF2604.ttf   (page 1 … page 604)
#   assets/images/mushaf/basmala.png              (the Basmala, 40% width)
#
# Two modes:
#   * dev (default) — only the first MUSHAF_DEV_PAGES pages (10), ~4.6 MB, so
#     the dev APK stays small. Pages past the limit show a "not bundled"
#     placeholder in the app instead of trying to render with the wrong font.
#   * full — all 604 pages. Enable for a production release with
#     `FULL_MUSHAF_BUILD=true` (CI reads the repository variable of that name).
#
# Run by `tool/bootstrap.sh` and by CI before `flutter pub get`; the pubspec
# declares the folders, so they must exist before the build. The mushaf stays
# 100% local at runtime — nothing here is fetched by the app.
set -euo pipefail
cd "$(dirname "$0")/.."

# Pinned so a later edit of the reference repository cannot change our build.
REF_COMMIT="ee04103b170c0d638eb72a0b1314829d7dc347c0"
FONT_DIR="assets/fonts/qcf"
IMAGE_DIR="assets/images/mushaf"
FONT_BASE="https://raw.githubusercontent.com/Epic-Apps-Hub/flutter-quran-app/$REF_COMMIT/assets/fonts/QCF2BSMLfonts"
BASMALA_URL="https://raw.githubusercontent.com/Epic-Apps-Hub/flutter-quran-app/$REF_COMMIT/assets/images/Basmala.png"

FULL="${FULL_MUSHAF_BUILD:-false}"
case "$FULL" in
  true|1|yes|TRUE|True) MODE="full" ;;
  *) MODE="dev" ;;
esac

if [ "$MODE" = "full" ]; then
  PAGES=604
else
  PAGES="${MUSHAF_DEV_PAGES:-10}"
  case "$PAGES" in ''|*[!0-9]*) PAGES=10 ;; esac
  [ "$PAGES" -gt 604 ] && PAGES=604
fi

MARKER="$FONT_DIR/.fetched-$REF_COMMIT-$MODE-$PAGES"

if [ -f "$MARKER" ] && [ -f "$IMAGE_DIR/basmala.png" ]; then
  echo "==> Mushaf assets already fetched ($MODE mode: $PAGES pages)"
  exit 0
fi

if [ "$MODE" = "full" ]; then
  echo "==> Fetching all 604 QCF page fonts (~208 MB on disk)"
else
  echo "==> Fetching the first $PAGES QCF page fonts (dev build, ~4.6 MB)"
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# The reference repository is ~215 MB. A blob-filtered, sparse clone fetches
# only the font folder and the images. The network can drop mid-pack, so the
# whole fetch is retried a few times before failing loudly.
fetch_all() {
  local dest="$1"
  rm -rf "$dest"
  git clone -q --filter=blob:none --no-checkout --depth 1 \
    https://github.com/Epic-Apps-Hub/flutter-quran-app.git "$dest"
  git -C "$dest" fetch -q --depth 1 origin "$REF_COMMIT"
  git -C "$dest" sparse-checkout init --cone
  git -C "$dest" sparse-checkout set assets/fonts/QCF2BSMLfonts assets/images
  git -C "$dest" checkout -q "$REF_COMMIT"
}

rm -rf "$FONT_DIR"
mkdir -p "$FONT_DIR" "$IMAGE_DIR"

if [ "$MODE" = "full" ]; then
  fetched=0
  for attempt in 1 2 3; do
    if fetch_all "$tmp/src"; then
      fetched=1
      break
    fi
    echo "Fetch attempt $attempt failed; retrying in 5s..." >&2
    sleep 5
  done
  if [ "$fetched" -ne 1 ]; then
    echo "Could not fetch the mushaf assets after 3 attempts." >&2
    exit 1
  fi
  cp "$tmp/src/assets/fonts/QCF2BSMLfonts/"QCF2*.ttf "$FONT_DIR/"
  cp "$tmp/src/assets/images/Basmala.png" "$IMAGE_DIR/basmala.png"
else
  for page in $(seq 1 "$PAGES"); do
    n="$(printf '%03d' "$page")"
    curl -fsSL --retry 5 --retry-all-errors --retry-delay 2 \
      "$FONT_BASE/QCF2${n}.ttf" -o "$FONT_DIR/QCF2${n}.ttf"
  done
  curl -fsSL --retry 5 --retry-all-errors --retry-delay 2 \
    "$BASMALA_URL" -o "$IMAGE_DIR/basmala.png"
fi

count="$(find "$FONT_DIR" -maxdepth 1 -type f -name 'QCF2*.ttf' | wc -l | tr -d ' ')"
if [ "$count" -ne "$PAGES" ]; then
  echo "Expected $PAGES page fonts, got $count." >&2
  exit 1
fi

touch "$MARKER"
echo "==> Mushaf assets ready ($count page fonts)"