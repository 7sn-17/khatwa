#!/usr/bin/env bash
# Fetch the QCF mushaf fonts and Basmala used by the reader.
#
# The Madani mushaf needs one TTF font per page — 604 files, ~208 MB on disk
# (~56 MB over the wire) — plus the Basmala image. They are too heavy to
# commit, so they are fetched from the public reference repository into
# gitignored folders:
#
#   assets/fonts/qcf/QCF2001.ttf … QCF2604.ttf   (page 1 … page 604)
#   assets/images/mushaf/basmala.png              (the Basmala, 40% width)
#
# Run by `tool/bootstrap.sh` and by CI before `flutter pub get`; the pubspec
# declares the folders, so they must exist before the build. The mushaf stays
# 100% local at runtime — nothing here is fetched by the app.
#
# The reference repository is ~215 MB. We do not download it: a blob-filtered,
# sparse clone fetches only the font folder and the two images (the git pack is
# ~56 MB; the checked-out fonts are ~208 MB on disk).
set -euo pipefail
cd "$(dirname "$0")/.."

# Pinned so a later edit of the reference repository cannot change our build.
REF_COMMIT="ee04103b170c0d638eb72a0b1314829d7dc347c0"
FONT_DIR="assets/fonts/qcf"
IMAGE_DIR="assets/images/mushaf"
MARKER="$FONT_DIR/.fetched-$REF_COMMIT"

if [ -f "$MARKER" ] && [ -f "$IMAGE_DIR/basmala.png" ]; then
  echo "==> Mushaf assets already fetched"
  exit 0
fi

echo "==> Fetching the QCF mushaf fonts and Basmala (~208 MB on disk)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# The reference repository is ~215 MB. A blob-filtered, sparse clone fetches
# only the font folder and the images. The network can drop mid-pack, so the
# whole fetch is retried a few times before failing loudly.
fetch_once() {
  local dest="$1"
  rm -rf "$dest"
  git clone -q --filter=blob:none --no-checkout --depth 1 \
    https://github.com/Epic-Apps-Hub/flutter-quran-app.git "$dest"
  git -C "$dest" fetch -q --depth 1 origin "$REF_COMMIT"
  git -C "$dest" sparse-checkout init --cone
  git -C "$dest" sparse-checkout set assets/fonts/QCF2BSMLfonts assets/images
  git -C "$dest" checkout -q "$REF_COMMIT"
}

fetched=0
for attempt in 1 2 3; do
  if fetch_once "$tmp/src"; then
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

src="$tmp/src"
rm -rf "$FONT_DIR"
mkdir -p "$FONT_DIR" "$IMAGE_DIR"
cp "$src/assets/fonts/QCF2BSMLfonts/"QCF2*.ttf "$FONT_DIR/"
cp "$src/assets/images/Basmala.png" "$IMAGE_DIR/basmala.png"

count="$(find "$FONT_DIR" -maxdepth 1 -type f -name 'QCF2*.ttf' | wc -l | tr -d ' ')"
if [ "$count" -ne 604 ]; then
  echo "Expected 604 page fonts, got $count." >&2
  exit 1
fi

touch "$MARKER"
echo "==> Mushaf assets ready ($count page fonts)"