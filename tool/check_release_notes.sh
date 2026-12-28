#!/usr/bin/env bash
#
# The one place the "what's new" rules live (owner, 2026-12-15; simplified
# 2026-12-28):
#
#   * the notes are for the member, not for us — no migrations, RPCs, CI, OTA,
#     Edge Functions, database, admin or penalty internals, no code terms;
#   * they are a very short plain Arabic introduction, no title, no headings,
#     no bullet symbols and no emoji;
#   * they are never empty, and they are Arabic.
#
# Every place that publishes notes should run this first. `ci.yml` runs it in
# `verify`, and `patch.yml` refuses blank notes of its own (so a patch can never
# publish an empty card either). Keep the forbidden words in THIS file only.
set -uo pipefail

notes_files=("release_notes/ar.txt" "release_notes/patch_ar.txt")

# Word-boundary, case-insensitive. Letters that appear in ordinary Arabic text
# are not used here, so the list can only bite Latin technical wording.
forbidden='migration|rpc|supabase|postgres|database|\bci\b|\bota\b|edge function|workflow|commit|deploy|admin|penalt|prompt|fptc|apk'

failed=0

for file in "${notes_files[@]}"; do
  [ -f "$file" ] || continue

  # Blank lines do not make a note. An empty note is a failed release.
  if [ -z "$(tr -d '[:space:]' < "$file")" ]; then
    echo "::error file=$file::the release notes are empty; a release must say what changed."
    failed=1
    continue
  fi

  hits="$(grep -inE "$forbidden" "$file" || true)"
  if [ -n "$hits" ]; then
    echo "::error file=$file::these lines carry internal wording a member must not read:"
    echo "$hits"
    failed=1
  fi
done

if [ "$failed" -ne 0 ]; then
  echo "Release notes rule: very short plain Arabic introduction, no title, no"
  echo "headings, no bullet symbols, no emoji, no internal detail. See docs/RELEASING.md."
fi

exit "$failed"