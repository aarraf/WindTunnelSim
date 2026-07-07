#!/bin/bash
# Fix boundary types in OpenFOAM polyMesh/boundary file.
#
# After gmshToFoam, all boundaries default to type 'patch'.
# This script changes specified patches to type 'wall' so that
# wall functions (k, epsilon, nut) work correctly for RANS.
#
# Usage:
#   bash fix_boundary_types.sh <boundary_file> <patch1> [patch2 ...]
#
# Example:
#   bash fix_boundary_types.sh constant/polyMesh/boundary ground obstacles

set -euo pipefail

if [ $# -lt 2 ]; then
    echo "Usage: $0 <boundary_file> <patch1> [patch2 ...]"
    exit 1
fi

BOUNDARY_FILE="$1"
shift

if [ ! -f "$BOUNDARY_FILE" ]; then
    echo "ERROR: Boundary file not found: $BOUNDARY_FILE" >&2
    exit 1
fi

for patch in "$@"; do
    if grep -q "$patch" "$BOUNDARY_FILE"; then
        sed -i "/${patch}/,/}/{s/type[[:space:]]*patch;/type            wall;/}" "$BOUNDARY_FILE"
        echo "  Fixed: '${patch}' -> wall"
    else
        echo "  Warning: patch '${patch}' not found in $BOUNDARY_FILE"
    fi
done
