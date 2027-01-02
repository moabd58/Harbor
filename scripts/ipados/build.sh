#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
pnpm run build:ipados
test -s dist-ipados/index.html
python3 scripts/ipados/mpv.py
exec scripts/ipados/xcode.sh "$@"
