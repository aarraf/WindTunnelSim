#!/bin/bash
# Run the windtunnel RANS + scalar transport simulation in OpenFOAM.
# Boundary leak variant: gas enters through the "leak" patch (ID 7).
#
# This script:
#   1. Copies the template case to a working directory
#   1b. Configures the leak boundary parameters (velocity, concentration)
#   2. Converts the gmsh mesh to OpenFOAM format
#   3. Fixes boundary types (ground, obstacles -> wall)
#   4. Checks mesh quality
#   5. Decomposes mesh for parallel run
#   6. Runs the steady-state RANS solver (k-epsilon) + scalar transport in parallel
#   7. Reconstructs parallel results
#   8. Exports results (U, p, k, epsilon, C) to VTK 
#
# Usage (inside the OpenFOAM container):
#   cd /home/openfoam/shared
#   bash scripts/openfoam/run/run_windtunnel_leak_emisson.sh [case_dir] [mesh_file] \
#        [nprocs] [leak_vel] [Q] [A_leak] [rho]
#
# Default:
#   case_dir     = results/openfoam_cases/windtunnel_leak
#   mesh_file    = meshes/windTunnel3D/mesh_surface_0_02_leak_ascii.msh
#   nprocs       = 20
#   leak_vel     = 2.0       (vertical leak velocity, m/s)
#   Q            = 4.3387e-6 (total emission rate, kg/s)
#   A_leak       = 1.9635e-3 (leak patch area, m^2)
#   rho          = 1.95      (emitted gas density, kg/m^3)
#
# The leak boundary concentration is computed as:
#   C_leak = Q / (rho * leak_vel * A_leak)
#
# Notes:
#   - OpenFOAM 11 Foundation scalarTransport syntax:
#       diffusivity  constant;   (scheme type)
#       D            <value>;    (coefficient)
#   - No volumetric source — gas enters only via the leak boundary patch

set -euo pipefail

# Source OpenFOAM environment if not already active
if [ -z "${WM_PROJECT:-}" ]; then
    echo "Sourcing OpenFOAM environment..."
    # shellcheck disable=SC1091
    source /opt/openfoam11/etc/bashrc 2>/dev/null || \
    source /opt/openfoam10/etc/bashrc 2>/dev/null || \
    { echo "ERROR: Cannot source OpenFOAM environment" >&2; exit 1; }
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/../../.." && pwd)"

TEMPLATE_DIR="$REPO_DIR/templates/windtunnel"
CASE_DIR="${1:-$REPO_DIR/results/boundary_leak/exp6_vel_2_1000}"
MESH_FILE="${2:-$REPO_DIR/meshes/mesh_surface_0_02_leak_ascii.msh}"
NPROCS="${3:-20}"

# Leak boundary parameters
LEAK_VEL="${4:-2.0}"
Q_EMISSION="${5:-4.361e-6}" # Total mass emission rate [kg/s] (ethanol: 40ml/7237s * rho_liquid )
A_LEAK="${6:-1.9635e-3}" # A = pi * r^2, r = 0.025 m (leak patch radius)
RHO="${7:-1.95}" # Emitted gas density [kg/m^3] (ideal ethanol vapor)

# Compute leak boundary concentration (volume fraction): C_leak = Q / (rho * vl * A_leak)
C_LEAK=$(python3 -c "print(${Q_EMISSION} / (${RHO} * ${LEAK_VEL} * ${A_LEAK}))")

echo "=============================================="
echo "  OpenFOAM Windtunnel RANS + Scalar Transport"
echo "  (Boundary Leak Source)"
echo "=============================================="
echo "  Template : $TEMPLATE_DIR"
echo "  Case     : $CASE_DIR"
echo "  Mesh     : $MESH_FILE"
echo "  Cores    : $NPROCS"
echo "  Leak vel : (0, 0, $LEAK_VEL) m/s"
echo "  Q        : $Q_EMISSION kg/s"
echo "  A_leak   : $A_LEAK m^2"
echo "  rho      : $RHO kg/m^3"
echo "  C_leak   : $C_LEAK  (= Q / (rho * vl * A_leak))"
echo ""

# ── 1. Copy template to working case directory ──────────────
echo "--- Step 1: Prepare case directory ---"
if [ -d "$CASE_DIR" ]; then
    echo "  Removing existing case directory..."
    rm -rf "$CASE_DIR"
fi
mkdir -p "$(dirname "$CASE_DIR")"
cp -r "$TEMPLATE_DIR" "$CASE_DIR"
echo "  Template copied to $CASE_DIR"

# ── 1b. Configure leak boundary conditions ─────────────────
echo "  Configuring leak boundary conditions..."
cd "$CASE_DIR"
# Set leak velocity in 0/U (block-scoped sed to avoid touching other patches)
sed -i "/^    leak/,/^    }/{s|value           uniform (.*);|value           uniform (0 0 $LEAK_VEL);|}" 0/U
# Set leak concentration in 0/C (block-scoped sed)
sed -i "/^    leak/,/^    }/{s/value           uniform .*/value           uniform $C_LEAK;/}" 0/C
echo "  Leak: velocity=(0, 0, $LEAK_VEL), C_leak=$C_LEAK"

# ── 2. Convert gmsh mesh ────────────────────────────────────
echo ""
echo "--- Step 2: Convert gmsh mesh (gmshToFoam) ---"
cd "$CASE_DIR"
gmshToFoam "$MESH_FILE"

# ── 3. Fix boundary types ───────────────────────────────────
echo ""
echo "--- Step 3: Fix boundary types (ground, obstacles -> wall) ---"
bash "$SCRIPT_DIR/../utils/fix_boundary_types.sh" \
    constant/polyMesh/boundary ground obstacles

# ── 4. Check mesh quality ───────────────────────────────────
echo ""
echo "--- Step 4: Check mesh quality ---"
checkMesh

# ── 5. Decompose mesh for parallel run ───────────────────────
echo ""
echo "--- Step 5: Decompose mesh ($NPROCS domains) ---"
# Update numberOfSubdomains in decomposeParDict to match NPROCS
sed -i "s/numberOfSubdomains.*/numberOfSubdomains  $NPROCS;/" system/decomposeParDict
decomposePar

# ── 6. Run the RANS solver in parallel ──────────────────────
echo ""
echo "--- Step 6: Run steady-state RANS solver ($NPROCS cores) ---"
LOG_FILE="$CASE_DIR/log.foamRun"
if command -v foamRun &> /dev/null; then
    echo "  Using: foamRun (OpenFOAM 11+)"
    echo "  Log:   $LOG_FILE"
    mpirun -np "$NPROCS" --oversubscribe foamRun -parallel 2>&1 | tee "$LOG_FILE"
elif command -v simpleFoam &> /dev/null; then
    echo "  Using: simpleFoam (OpenFOAM <=10)"
    echo "  Log:   $LOG_FILE"
    mpirun -np "$NPROCS" --oversubscribe simpleFoam -parallel 2>&1 | tee "$LOG_FILE"
else
    echo "ERROR: Neither foamRun nor simpleFoam found on PATH" >&2
    exit 1
fi

# ── 7. Reconstruct results ───────────────────────────────────
echo ""
echo "--- Step 7: Reconstruct parallel results ---"
reconstructPar -latestTime

# ── 8. Export to VTK ─────────────────────────────────────────
echo ""
echo "--- Step 8: Export results to VTK ---"
if command -v foamToVTK &> /dev/null; then
    # Disable FPE trapping — fields may contain Inf in unused regions
    FOAM_SIGFPE=false foamToVTK -latestTime || \
        echo "  WARNING: foamToVTK failed. Use the .foam file instead."
    echo "  VTK files written to: $CASE_DIR/VTK/"
else
    echo "  foamToVTK not available — skipping VTK export."
    echo "  Results can still be read via the .foam file (native format)."
fi

# ── 9. Create .foam sentinel file ────────────────────────────
touch windtunnel.foam

echo ""
echo "=============================================="
echo "  DONE"
echo "=============================================="
echo ""
echo "Results at: $CASE_DIR"
echo ""
echo "  Native read (PyVista POpenFOAMReader):"
echo "    $CASE_DIR/windtunnel.foam"
echo ""
echo "  VTK files (if exported):"
echo "    $CASE_DIR/VTK/"

