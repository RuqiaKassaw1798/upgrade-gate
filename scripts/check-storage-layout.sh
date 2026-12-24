#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 ]]; then
    echo "Usage: $0 OldContract NewContract" >&2
    exit 2
fi

# One line per variable: name, slot, offset, type
layout() {
    forge inspect --json "$1" storage-layout |
        jq -er '.types as $t | .storage[] | "\(.label) \(.slot) \(.offset) \($t[.type].label)"'
}

old=$(layout "$1")
new=$(layout "$2")

# The new layout must START with every line of the old one.
if [[ "$new"$'\n' == "$old"$'\n'* ]]; then
    echo "PASS: $2 keeps the storage layout of $1"
else
    echo "FAIL: $2 changes the storage layout of $1"
    exit 1
fi
