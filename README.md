# WindTunnelSim
Gas dispersion simulation of RedVapor Wind Tunnel experiment usign OpenFOAM

## RedVapor Dataset 

[Github](https://github.com/DLR-KN/red-vapor)


## Quick Start

### 1. Start Containers

```bash
docker compose up -d
```

### 2. Run the OpenFOAM Simulation

```bash
docker compose exec openfoam bash
# inside the container:
source /opt/openfoam11/etc/bashrc
cd /home/openfoam/shared
bash scripts/openfoam/run/windtunnel.sh
```

This will:

1. Copy the template case from `openfoam/templates/windtunnel/`
2. Convert the gmsh mesh to OpenFOAM format via `gmshToFoam`
3. Set `ground` and `obstacles` patches to `wall` type
4. Check mesh quality (`checkMesh`)
5. Decompose for parallel run (scotch, default 20 cores)
6. Run steady-state k-ε RANS + passive scalar transport (SIMPLE, up to 10,000 iterations, 20 MPI ranks)
7. Reconstruct parallel results
8. Export to VTK format



# Wind Tunnel RANS Case — Boundary Leak Source

Steady-state incompressible RANS simulation of the DLR wind tunnel experiment using the standard k-ε turbulence model. Gas enters through a boundary leak patch (ID 7) with prescribed velocity and concentration, instead of a distributed volumetric source.

## Domain

| Property | Value |
|----------|-------|
| Geometry | 3D wind tunnel with rectangular obstacles |
| Bounding box | (-1.65, -1.3, 0) to (1.25, 1.3, 0.7) m |
| Tunnel height | 0.35 m |
| Mesh | Unstructured tetrahedral (gmsh) |
| Cells | 536,716 |
| Points | 100,335 |
| Source | `meshes/windTunnel3D/mesh_surface_0_02_leak_ascii.msh` (MSH 2.2 ASCII) |

> **Mesh format requirement:** `gmshToFoam` requires **MSH 2.2 ASCII** format. Binary or MSH4 files will fail.
> Convert if needed:
> ```bash
> gmsh -3 -format msh2 -ascii mesh.msh -o mesh_ascii.msh
> ```

## Boundary Patches

| Patch | ID | Type | BC (U) | BC (p) | BC (k) | BC (ε) |
|-------|----|------|--------|--------|--------|--------|
| inflow | 1 | patch | Power-law profile | zeroGradient | fixedValue 0.00735 | fixedValue 0.00422 |
| outflow | 2 | patch | inletOutlet | fixedValue 0 | inletOutlet | inletOutlet |
| sides | 3 | patch | slip | zeroGradient | zeroGradient | zeroGradient |
| top | 4 | patch | slip | zeroGradient | zeroGradient | zeroGradient |
| ground | 5 | wall | noSlip | zeroGradient | kqRWallFunction | epsilonWallFunction |
| obstacles | 6 | wall | noSlip | zeroGradient | kqRWallFunction | epsilonWallFunction |
| leak | 7 | patch | fixedValue (0 0 0.2) | zeroGradient | fixedValue 1.5e-4 | fixedValue 4.3e-4 |

## Inlet Velocity Profile

Power law (codedFixedValue):

$$U_x(z) = -U_\text{ref} \left(\frac{z}{H}\right)^\alpha$$

| Parameter | Symbol | Value |
|-----------|--------|-------|
| Reference velocity | $U_\text{ref}$ | 1.4 m/s |
| Tunnel height | $H$ | 0.35 m |
| Power-law exponent | $\alpha$ | 0.245 |

## Inlet Turbulence

Derived from turbulence intensity and mixing length:

$$k_\text{in} = \frac{3}{2} (I \cdot U_\text{ref})^2 = 0.00735 \;\text{m}^2/\text{s}^2$$

$$\varepsilon_\text{in} = \frac{C_\mu^{3/4} \, k^{3/2}}{l_\text{ratio} \cdot L_\text{char}} = 0.00422 \;\text{m}^2/\text{s}^3$$

| Parameter | Symbol | Value |
|-----------|--------|-------|
| Turbulence intensity | $I$ | 0.05 (5%) |
| Mixing length ratio | $l_\text{ratio}$ | 0.07 |
| Characteristic length | $L_\text{char}$ | 0.35 m |
| $C_\mu$ | $C_\mu$ | 0.09 |

## Fluid Properties

| Property | Value | Unit |
|----------|-------|------|
| Kinematic viscosity $\nu$ | 1×10⁻⁴ | m²/s |
| Density (incompressible) | — | not required |

Note: The solver works with kinematic quantities. Pressure is $p/\rho$ in m²/s².

## Turbulence Model

Standard k-ε with default coefficients:

| Coefficient | Value |
|-------------|-------|
| $C_\mu$ | 0.09 |
| $C_1$ | 1.44 |
| $C_2$ | 1.92 |
| $\sigma_k$ | 1.0 |
| $\sigma_\varepsilon$ | 1.3 |

Wall treatment: high-Re wall functions (`kqRWallFunction`, `epsilonWallFunction`, `nutkWallFunction`).

## Numerical Schemes (`fvSchemes`)

| Term | Scheme |
|------|--------|
| Time | steadyState |
| Gradient | Gauss linear (cell-limited for U) |
| Convection (U) | bounded Gauss linearUpwind grad(U) |
| Convection (k, ε) | bounded Gauss upwind |
| Laplacian | Gauss linear limited corrected 0.5 |
| snGrad | limited corrected 0.5 |
| Wall distance | meshWave |

## Solver Settings (`fvSolution`)

**Algorithm:** SIMPLE (consistent variant)

| Parameter | Value |
|-----------|-------|
| Non-orthogonal correctors | 2 |
| Max iterations | 10,000 |

**Linear solvers:**

| Field | Solver | Preconditioner | Tolerance | relTol |
|-------|--------|----------------|-----------|--------|
| p | PCG | DIC | 1e-7 | 0.01 |
| U, k, ε | PBiCGStab | DILU | 1e-8 | 0.1 |

**Relaxation factors:**

| Field | Factor |
|-------|--------|
| U | 0.5 |
| p | 0.3 |
| k | 0.5 |
| ε | 0.5 |

**Convergence criteria** (on initial residuals):

| Field | Tolerance |
|-------|-----------|
| U | 1e-5 |
| p | 1e-5 |
| k, ε | 1e-5 |

## Parallel Execution

Domain decomposition via `scotch` (automatic load balancing). Default: 20 MPI ranks.

```bash
decomposePar                                    # split mesh
mpirun -np 20 foamRun -parallel 2>&1 | tee log.foamRun  # solve
reconstructPar -latestTime                       # merge results
```

## Output Fields

| Field | Symbol | Unit | Description |
|-------|--------|------|-------------|
| U | $\mathbf{u}$ | m/s | Velocity vector |
| p | $p/\rho$ | m²/s² | Kinematic pressure |
| k | $k$ | m²/s² | Turbulent kinetic energy |
| epsilon | $\varepsilon$ | m²/s³ | Turbulent dissipation rate |
| nut | $\nu_t$ | m²/s | Turbulent kinematic viscosity |
| phi | $\phi$ | m³/s | Face volume flux |

## Convergence Monitoring

Residual monitoring is enabled via a `residuals` function object in `controlDict`. Monitor from a separate terminal:

```bash
# From the host (volume-mounted)
tail -f openfoam/cases/windtunnel/log.foamRun | grep "Initial residual"
```

## Mesh Quality (checkMesh)

| Metric | Value | Status |
|--------|-------|--------|
| Max aspect ratio | 4.89 | OK |
| Max non-orthogonality | 57.6° (avg 14.5°) | OK |
| Max skewness | 0.68 | OK |
| Boundary openness | ~1e-16 | OK |

## Scalar Transport (Gas Dispersion)

A passive scalar `C` (gas concentration) is solved alongside the RANS equations via the `scalarTransport` function object in `controlDict`. The RANS velocity flux `phi` advects the scalar. Gas enters through the "leak" boundary patch with prescribed concentration; no volumetric source is used.

### Advection-Diffusion PDE

$$\nabla \cdot (\phi\, C) - \nabla \cdot (D\, \nabla C) = 0$$

| Parameter | Value | Source |
|-----------|-------|--------|
| Effective diffusivity $D$ | 1.1×10⁻⁵ m²/s | `controlDict` → `scalarTransport.D` |
| Diffusivity scheme | `constant` | `controlDict` → `scalarTransport.diffusivity` |
| Convection scheme | bounded Gauss upwind | `fvSchemes` → `div(phi,C)` |
| Relaxation factor | 0.7 | `fvSolution` → `relaxationFactors` |

> **OpenFOAM 11 Foundation syntax**: The `scalarTransport` function object requires
> `diffusivity constant;` (the scheme type) and `D <value>;` (the coefficient) as
> separate entries. The ESI/com version uses `D <value>;` alone.

### Boundary Conditions for `C`

| Patch | Type | Value | Physical meaning |
|-------|------|-------|------------------|
| inflow | fixedValue | 0 | Clean air (zero Dirichlet) |
| outflow | inletOutlet | 0 | Advective outflow, zero on backflow |
| ground | zeroGradient | — | No flux (homogeneous Neumann) |
| obstacles | zeroGradient | — | No flux |
| sides | zeroGradient | — | No flux |
| top | zeroGradient | — | No flux |
| leak | fixedValue | $C_\text{leak}$ | Gas source (computed from emission rate $Q$; see below) |

### Leak Boundary Source

Gas enters the domain through the "leak" boundary patch (ID 7) with:
- **Velocity**: $\mathbf{v}_l = (0, 0, v_l)$ with $v_l$ set via CLI (default 2.0 m/s, vertical upward)
- **Concentration**: $C_\text{leak}$ computed from the total emission rate $Q$

No volumetric source is used (`constant/fvOptions` is empty).

**Emission rate formula (incompressible):**

$$Q = \rho \, v_l \, A_\text{leak} \, C_\text{leak}$$

The run script computes the boundary concentration as:

$$C_\text{leak} = \frac{Q}{\rho \, v_l \, A_\text{leak}}$$

**CLI parameters:**

| Arg | Parameter | Default | Description |
|-----|-----------|---------|-------------|
| 4 | `leak_vel` | 2.0 | Leak exit velocity $v_l$ [m/s] |
| 5 | `Q` | 4.3387e-6 | Total emission rate [kg/s] |
| 6 | `A_leak` | 1.9635e-3 | Leak patch area [m²] |
| 7 | `rho` | 1.95 | Emitted gas density [kg/m³] |

```bash
bash scripts/openfoam/run/windtunnel.sh <case_dir> <mesh> <nprocs>  <leak_vel> <Q> <A_leak> <rho>
```


## File Structure

```
openfoam/templates/windtunnel_leak/
├── 0/                              Initial & boundary conditions
│   ├── U                           Velocity (power-law inlet, noSlip walls, slip sides/top, fixedValue leak)
│   ├── p                           Kinematic pressure (fixedValue outlet, zeroGradient elsewhere)
│   ├── k                           Turbulent kinetic energy (wall functions, fixedValue leak)
│   ├── epsilon                     Turbulent dissipation (wall functions, fixedValue leak)
│   ├── nut                         Turbulent viscosity (nutkWallFunction, calculated leak)
│   └── C                           Gas concentration (fixedValue 0 inlet, fixedValue 1 leak, zeroGradient walls)
├── constant/
│   ├── physicalProperties          Kinematic viscosity ν = 1e-4 m²/s
│   ├── momentumTransport           k-ε RANS model selection
│   └── fvOptions                   Empty — no volumetric source (gas enters via leak BC)
├── system/
│   ├── controlDict                 Solver control, residual monitoring, scalarTransport
│   ├── fvSchemes                   Discretization schemes (incl. div(phi,C))
│   ├── fvSolution                  SIMPLE settings, relaxation, convergence (incl. C)
│   ├── decomposeParDict            Parallel decomposition (scotch, 20 domains)
│   └── changeDictionaryDict        Boundary type patches
└── README.md                       This file
```
