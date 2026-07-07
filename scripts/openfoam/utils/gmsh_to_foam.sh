#!/bin/bash
# Convert a gmsh .msh mesh to OpenFOAM polyMesh format.
#
# Usage:
#   bash gmsh_to_foam.sh <mesh.msh> <case_dir> [wall_patches...]
#
# Example:
#   bash gmsh_to_foam.sh meshes/windTunnel3D/mesh_surface_0_02.msh \
#        openfoam/cases/windtunnel ground obstacles
#
# Requires: OpenFOAM environment sourced (gmshToFoam on PATH).

set -euo pipefail

# Source OpenFOAM environment if not already active
if [ -z "${WM_PROJECT:-}" ]; then
    echo "Sourcing OpenFOAM environment..."
    # shellcheck disable=SC1091
    source /opt/openfoam11/etc/bashrc 2>/dev/null || \
    source /opt/openfoam10/etc/bashrc 2>/dev/null || \
    { echo "ERROR: Cannot source OpenFOAM environment" >&2; exit 1; }
fi

if [ $# -lt 2 ]; then
    echo "Usage: $0 <mesh.msh> <case_dir> [wall_patches...]"
    exit 1
fi

MESH_FILE="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
CASE_DIR="$2"
shift 2
WALL_PATCHES=("$@")

if [ ! -f "$MESH_FILE" ]; then
    echo "ERROR: Mesh file not found: $MESH_FILE" >&2
    exit 1
fi

echo "=== Gmsh to OpenFOAM Mesh Conversion ==="
echo "  Mesh: $MESH_FILE"
echo "  Case: $CASE_DIR"

cd "$CASE_DIR"

echo ""
echo "--- Running gmshToFoam ---"
gmshToFoam "$MESH_FILE"

# Fix wall boundary types if specified
if [ ${#WALL_PATCHES[@]} -gt 0 ]; then
    echo ""
    echo "--- Setting wall boundary types: ${WALL_PATCHES[*]} ---"
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    bash "$SCRIPT_DIR/fix_boundary_types.sh" \
        constant/polyMesh/boundary "${WALL_PATCHES[@]}"
fi

echo ""
echo "--- Checking mesh quality ---"
checkMesh

echo ""
echo "Mesh conversion complete."
