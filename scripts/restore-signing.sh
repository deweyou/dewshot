#!/bin/bash
set -eu
exec /usr/bin/python3 -I "$(dirname "$0")/signing_transfer.py" restore "$@"
