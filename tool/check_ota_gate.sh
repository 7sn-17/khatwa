#!/usr/bin/env bash
#
# The strict golden rule's gate (AGENTS.md → **Strict Golden Rules**):
#
#   A release MUST ALWAYS be a patchable OTA host (`ota: true`). If CI fails to
#   produce a patchable host, the release job must be aborted. Never publish a
#   non-OTA build.
#
# It lives in one script so the release job and its self-test (`ci.yml`, the
# `ota_gate_self_test` job, run with `-f drill_ota_gate=true`) perform **the
# same** check — a rule you cannot demonstrate is a rule you are only trusting.
#
# Usage: tool/check_ota_gate.sh [path/to/update.json]
set -euo pipefail

catalog="${1:-build/app/outputs/flutter-apk/update.json}"

if [ ! -f "$catalog" ]; then
  echo "::error title=Release aborted: Host is not OTA-patchable::$catalog does not exist, so there is no catalog to check."
  exit 1
fi

ota="$(jq -r '.ota // false' "$catalog")"
code="$(jq -r '.versionCode // "?"' "$catalog")"
echo "update.json (versionCode ${code}) ota: ${ota}"

if [ "$ota" != "true" ]; then
  echo "::error title=Release aborted: Host is not OTA-patchable::update.json says ota=${ota}, and a release must ALWAYS be a patchable OTA host (AGENTS.md → Strict Golden Rules). Nothing was uploaded or published."
  {
    echo "## Release aborted: Host is not OTA-patchable"
    echo ""
    echo "\`update.json\` carries \`ota: ${ota}\` for versionCode \`${code}\`."
    echo "A release that cannot be hot-fixed must not ship — see"
    echo "**Strict Golden Rules** in \`AGENTS.md\`. Nothing was uploaded or"
    echo "published."
  } >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
  exit 1
fi

echo "The host is patchable (ota: true) — the release may be published."
