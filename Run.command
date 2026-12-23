#!/bin/sh
set -eu
cd "$(dirname "$0")"
export PATH="/opt/local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
exec /usr/bin/env python3 -B folio.py "$@"
