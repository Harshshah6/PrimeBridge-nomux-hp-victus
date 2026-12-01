#!/bin/sh
# Compatibility wrapper. The maintained installer is scripts/install-nvrmfb.sh.
set -e
exec "$(dirname "$0")/scripts/install-nvrmfb.sh" "$@"
