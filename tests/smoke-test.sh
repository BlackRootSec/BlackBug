#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/blackbug.sh"

bash -n "$SCRIPT"
HELP_OUTPUT="$(bash "$SCRIPT" -h)"
grep -Fq 'Usage: ./blackbug' <<<"$HELP_OUTPUT"
grep -Fq 'Display a summary of all tools that failed' <<<"$HELP_OUTPUT"
printf '%s\n' 'BLACKBUG smoke tests passed (syntax + help path).'
