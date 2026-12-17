#!/usr/bin/env bash
#
# Fills the ready-to-paste Telegram post for a release (owner, 2026-12-16d).
#
# The owner's workflow is deliberately two steps and no more:
#
#   1. upload the APK to the channel;
#   2. paste this post.
#
# So the release run writes the post itself, from `release_notes/ar.txt` — the
# same text the in-app update dialog shows — and the two can therefore never
# disagree about what the version changed.
#
#   tool/telegram_post.sh --version v1.1.0 [--arm64] [--arm32] \
#       [--size64 "29.7 MB"] [--size32 "27.5 MB"] [--out FILE]
#
# With no `--out`, the post is printed to stdout. Anything the member reads is
# Arabic, and the body is never re-worded here: this script adds the version
# line, the download lines and nothing else.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NOTES="$ROOT/release_notes/ar.txt"

version=""
arm64=false
arm32=false
size64=""
size32=""
out=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --version) version="$2"; shift 2 ;;
    --arm64) arm64=true; shift ;;
    --arm32) arm32=true; shift ;;
    --size64) size64="$2"; shift 2 ;;
    --size32) size32="$2"; shift 2 ;;
    --notes) NOTES="$2"; shift 2 ;;
    --out) out="$2"; shift 2 ;;
    *) echo "telegram_post: unknown argument: $1" >&2; exit 2 ;;
  esac
done

if [ -z "$version" ]; then
  echo "telegram_post: --version is required (e.g. --version v1.1.0)" >&2
  exit 2
fi
# `v1.1.0` and `1.1.0` are the same release; the post shows the tag shape.
case "$version" in v*) tag="$version" ;; *) tag="v$version" ;; esac

if [ ! -f "$NOTES" ]; then
  echo "telegram_post: the release notes are missing at $NOTES" >&2
  exit 1
fi
if [ -z "$(tr -d '[:space:]' < "$NOTES")" ]; then
  echo "telegram_post: the release notes are empty; a release must say what changed." >&2
  exit 1
fi
if [ "$arm64" != true ] && [ "$arm32" != true ]; then
  echo "telegram_post: no architecture was named; pass --arm64 and/or --arm32." >&2
  exit 2
fi

# The same words the app already uses for the two architectures, so a member who
# read the website or the update dialog recognises them here.
words_arm64="للأجهزة الحديثة (64-بت)"
words_arm32="للأجهزة القديمة (32-بت)"

write() {
  printf '✨ إصدار جديد من «خطوة» — %s\n\n' "$tag"
  # The body: the reviewed release notes, verbatim, with their closing du'a.
  cat "$NOTES"
  printf '\n\n'
  printf '⬇️ التحميل من هذه القناة:\n\n'
  if [ "$arm64" = true ]; then
    if [ -n "$size64" ]; then
      printf '• %s: Khatwa.apk (%s)\n' "$words_arm64" "$size64"
    else
      printf '• %s: Khatwa.apk\n' "$words_arm64"
    fi
  fi
  if [ "$arm32" = true ]; then
    if [ -n "$size32" ]; then
      printf '• %s: Khatwa-armeabi-v7a.apk (%s)\n' "$words_arm32" "$size32"
    else
      printf '• %s: Khatwa-armeabi-v7a.apk\n' "$words_arm32"
    fi
  fi
  printf '\nنزّل الملف المناسب لهاتفك وثبّته مباشرةً.\n'
}

if [ -n "$out" ]; then
  mkdir -p "$(dirname "$out")"
  write > "$out"
  echo "Wrote the Telegram post to $out"
else
  write
fi
