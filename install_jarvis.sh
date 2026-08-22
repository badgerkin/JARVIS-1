#!/usr/bin/env bash
# ==============================================================================
# JARVIS-1 installer  --  https://github.com/CraftJarvis/JARVIS-1
#
# Follows the README ("Install Dependencies") and fills in everything the README
# leaves out but that a clean Ubuntu 24.04 (Noble) box actually needs.  See the
# "WHY" comments next to each non-README step.
#
# Usage:  ./install_jarvis.sh [options]
#   --env-name NAME     conda env name                     (default: jarvis)
#   --python VERSION    python version                     (default: 3.10)
#   --cpu | --cuda      force the torch build              (default: autodetect)
#   --skip-apt          don't touch apt (no sudo available)
#   --skip-mcp          don't build MCP-Reborn
#   --force-mcp         rebuild MCP-Reborn even if a jar already exists
#   --skip-weights      don't download STEVE-1/VPT/MineCLIP weights
#   --clean             remove the conda env before installing (same as
#                       --recreate-env)
#   --recreate-env      delete and recreate the conda env first
#   --smoke-test        after installing, load the model weights and boot a
#                       headless Minecraft instance (a few minutes, no API calls)
#   -h | --help
# ==============================================================================

set -eo pipefail

# ------------------------------------------------------------------------------
# Options
# ------------------------------------------------------------------------------
ENV_NAME="jarvis"
PY_VERSION="3.10"
TORCH_FLAVOR="auto"
DO_APT=true
DO_MCP=true
FORCE_MCP=false
DO_WEIGHTS=true
RECREATE_ENV=false
SMOKE_TEST=false

usage() { sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; exit 0; }

while [ $# -gt 0 ]; do
    case "$1" in
        --env-name)     ENV_NAME="$2"; shift 2 ;;
        --python)       PY_VERSION="$2"; shift 2 ;;
        --cpu)          TORCH_FLAVOR="cpu"; shift ;;
        --cuda)         TORCH_FLAVOR="cuda"; shift ;;
        --skip-apt)     DO_APT=false; shift ;;
        --skip-mcp)     DO_MCP=false; shift ;;
        --force-mcp)    FORCE_MCP=true; shift ;;
        --skip-weights) DO_WEIGHTS=false; shift ;;
        --clean)        RECREATE_ENV=true; shift ;;
        --recreate-env) RECREATE_ENV=true; shift ;;
        --smoke-test)   SMOKE_TEST=true; shift ;;
        -h|--help)      usage ;;
        *) echo "Unknown option: $1 (try --help)" >&2; exit 1 ;;
    esac
done

# ------------------------------------------------------------------------------
# Output helpers
# ------------------------------------------------------------------------------
BOLD="\033[1m"; GREEN="\033[0;32m"; BLUE="\033[0;34m"
YELLOW="\033[1;33m"; RED="\033[0;31m"; NC="\033[0m"

log_info()    { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[ OK ]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error()   { echo -e "${RED}[FAIL]${NC} $1"; }
log_step()    { echo -e "\n${BOLD}${BLUE}==> $1${NC}"; }

fail() { log_error "$1"; exit 1; }

# ==============================================================================
# 1. Host inspection
# ==============================================================================
log_step "Step 1/9  Inspecting the host"

[ "$(uname -s)" = "Linux" ] || fail "JARVIS-1 is Linux-only (README). Detected: $(uname -s)"
ARCH="$(uname -m)"
[ "$ARCH" = "x86_64" ] || log_warning "Architecture is $ARCH; MCP-Reborn/LWJGL and the VPT wheels target x86_64."

DISTRO_ID=""; DISTRO_CODENAME=""
if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    DISTRO_ID="${ID:-}"; DISTRO_CODENAME="${VERSION_CODENAME:-}"
    log_info "Distribution: ${PRETTY_NAME:-unknown}"
fi
log_info "Architecture:  ${ARCH}, $(nproc) CPUs, $(free -g | awk '/^Mem:/{print $2}') GiB RAM"

# WHY: MCP-Reborn's gradle cache, the Minecraft assets and the STEVE-1/VPT
# weights together run to roughly 15 GB. Failing here beats failing 40 minutes in.
AVAIL_GB=$(df -BG --output=avail "$HOME" | tail -1 | tr -dc '0-9')
if [ -n "$AVAIL_GB" ] && [ "$AVAIL_GB" -lt 20 ]; then
    log_warning "Only ${AVAIL_GB} GiB free under \$HOME. ~20 GiB is recommended (gradle cache + model weights)."
fi

HAS_NVIDIA=false
if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi >/dev/null 2>&1; then
    HAS_NVIDIA=true
    log_info "GPU: $(nvidia-smi --query-gpu=name --format=csv,noheader | head -n1)"
else
    # WHY: the upstream code hardcoded device="cuda"; this fork falls back to CPU,
    # but inference is slow enough that it is worth saying out loud.
    log_warning "No usable NVIDIA GPU found - torch will be installed CPU-only and the agent will run slowly."
fi
[ "$TORCH_FLAVOR" = "auto" ] && { [ "$HAS_NVIDIA" = true ] && TORCH_FLAVOR="cuda" || TORCH_FLAVOR="cpu"; }

# ==============================================================================
# 2. System packages
# ==============================================================================
log_step "Step 2/9  System packages (OpenGL / X11 / build tools)"

if [ "$DO_APT" = false ]; then
    log_info "--skip-apt given; skipping apt entirely."
elif ! command -v apt-get >/dev/null 2>&1; then
    log_warning "Not a Debian/Ubuntu host. Install by hand: an OpenGL runtime, the X11 client libs, xvfb, git, patch, unzip."
else
    # WHY (all of this is missing from the README):
    #  * MCP-Reborn is a real Minecraft client: LWJGL dlopen()s libGL and the
    #    libX11/libXcursor/libXrandr/libXinerama/libXi/libXxf86vm family at runtime,
    #    even under Xvfb. A missing one surfaces as an opaque UnsatisfiedLinkError.
    #  * xvfb is what the README's `xvfb-run` line needs, but never installs.
    #  * scripts/patch_mcp.sh needs `patch`; setup_mcp.sh needs `git`;
    #    download_weights.sh needs `wget` and `unzip`.
    #  * av==11.0.0 (pinned in pyproject.toml) ships an sdist and *no wheels at
    #    all*, so pip always compiles it against the system FFmpeg. Without the
    #    libav*-dev headers the build dies in a wall of C errors.
    CANDIDATE_PKGS=(
        build-essential git curl wget unzip tar bzip2 patch pkg-config
        libavformat-dev libavcodec-dev libavdevice-dev libavutil-dev
        libavfilter-dev libswscale-dev libswresample-dev
        xvfb x11-xserver-utils xauth
        libgl1 libglx-mesa0 libgl1-mesa-dri libglu1-mesa libegl1 libosmesa6 mesa-utils
        libx11-6 libxext6 libxrender1 libxtst6
        libxcursor1 libxrandr2 libxinerama1 libxi6 libxxf86vm1
        # WHY: pre-24.04 name for the GLX runtime. Dropped in Noble, where libgl1 +
        # libglx-mesa0 replace it. Filtered out below on releases that lack it.
        libgl1-mesa-glx
    )

    # WHY: apt-get install aborts on the *first* uninstallable name and then
    # installs nothing at all, so drop names this release cannot supply.
    # `apt-cache show` is not the test to use: on Noble it still prints a stub
    # record for libgl1-mesa-glx even though the package is gone. Only
    # `apt-cache policy` reports the truth, as "Candidate: (none)".
    apt_installable() {
        apt-cache policy "$1" 2>/dev/null | grep -q '^  Candidate: [^(]'
    }

    MISSING_PKGS=()
    UNAVAILABLE_PKGS=()
    for pkg in "${CANDIDATE_PKGS[@]}"; do
        dpkg -s "$pkg" >/dev/null 2>&1 && continue
        if apt_installable "$pkg"; then
            MISSING_PKGS+=("$pkg")
        else
            UNAVAILABLE_PKGS+=("$pkg")
        fi
    done

    [ ${#UNAVAILABLE_PKGS[@]} -gt 0 ] && \
        log_info "Not offered by ${DISTRO_ID:-this release} ${DISTRO_CODENAME}, skipping: ${UNAVAILABLE_PKGS[*]}"

    if [ ${#MISSING_PKGS[@]} -eq 0 ]; then
        log_success "All required system libraries are already installed."
    else
        log_info "Installing: ${MISSING_PKGS[*]}"
        APT_PREFIX=""
        if [ "$(id -u)" -ne 0 ]; then
            command -v sudo >/dev/null 2>&1 || \
                fail "Need root or sudo to install: ${MISSING_PKGS[*]} (or re-run with --skip-apt)"
            APT_PREFIX="sudo"
        fi
        $APT_PREFIX apt-get update
        DEBIAN_FRONTEND=noninteractive $APT_PREFIX apt-get install -y "${MISSING_PKGS[@]}" \
            || fail "apt-get install failed. Install the packages above by hand, then re-run with --skip-apt."
        log_success "System packages installed."
    fi
fi

# ==============================================================================
# 3. Conda
# ==============================================================================
log_step "Step 3/9  Conda"

CONDA_BASE=""
for c in "$(command -v conda 2>/dev/null)" \
         "$HOME/miniconda3/bin/conda" "$HOME/miniforge3/bin/conda" \
         "$HOME/anaconda3/bin/conda" "/opt/conda/bin/conda"; do
    if [ -n "$c" ] && [ -x "$c" ]; then
        CONDA_BASE="$("$c" info --base)"
        break
    fi
done

if [ -z "$CONDA_BASE" ]; then
    log_info "No conda found; installing Miniconda into \$HOME/miniconda3 ..."
    INSTALLER="$(mktemp -d)/miniconda.sh"
    wget -q "https://repo.anaconda.com/miniconda/Miniconda3-latest-Linux-${ARCH}.sh" -O "$INSTALLER" \
        || fail "Could not download the Miniconda installer."
    bash "$INSTALLER" -b -p "$HOME/miniconda3"
    rm -f "$INSTALLER"
    CONDA_BASE="$HOME/miniconda3"
    "$CONDA_BASE/bin/conda" init bash >/dev/null || true
    log_success "Miniconda installed at $CONDA_BASE"
fi

# WHY: `conda activate` is a shell function. Sourcing conda.sh is the only way to
# get it inside a non-interactive script - `conda activate` alone fails here.
# shellcheck disable=SC1091
. "${CONDA_BASE}/etc/profile.d/conda.sh"
log_info "Using conda at ${CONDA_BASE} ($(conda --version))"

# WHY: recent conda releases refuse to solve against the `defaults` channel until
# the Anaconda ToS is accepted, and `defaults` carries no openjdk 8 anyway.
# Pinning conda-forge with --override-channels sidesteps both problems.
CHANNEL_ARGS=(-c conda-forge --override-channels)

# ==============================================================================
# 4. Conda environment: Python 3.10 + OpenJDK 8
# ==============================================================================
log_step "Step 4/9  Conda environment '${ENV_NAME}' (python ${PY_VERSION} + openjdk 8)"

env_exists() { conda env list | awk '{print $1}' | grep -qx "$1"; }

if [ "$RECREATE_ENV" = true ] && env_exists "$ENV_NAME"; then
    log_warning "--clean: removing the existing '${ENV_NAME}' environment."
    conda env remove -y -n "$ENV_NAME"
fi

if env_exists "$ENV_NAME"; then
    log_info "Environment '${ENV_NAME}' already exists; reusing it."
else
    # WHY openjdk from conda: Ubuntu 24.04 dropped openjdk-8 from the archive, and
    # MCP-Reborn 1.16.5 / ForgeGradle only build under JDK 8. Getting it from
    # conda-forge keeps the whole thing self-contained and root-free.
    log_info "Creating '${ENV_NAME}' ..."
    conda create -y -n "$ENV_NAME" "${CHANNEL_ARGS[@]}" "python=${PY_VERSION}" "openjdk=8"
fi

conda activate "$ENV_NAME"
[ -n "${CONDA_PREFIX:-}" ] || fail "conda activate ${ENV_NAME} did not take effect."

# WHY: the solver will happily hand back a different Python if the env already
# existed or a pin got dropped - and av==11.0.0 / gym==0.23.1 have no wheels
# outside 3.10, so this silently poisons the install. Check, don't assume.
ACTUAL_PY="$(python -c 'import sys; print("%d.%d" % sys.version_info[:2])')"
if [ "$ACTUAL_PY" != "$PY_VERSION" ]; then
    fail "Environment '${ENV_NAME}' is on Python ${ACTUAL_PY}, not ${PY_VERSION}. Re-run with --clean."
fi
log_success "Python ${ACTUAL_PY} at $(command -v python)"

# Java 8 must come from the env, not from whatever the host happens to have.
if [ ! -x "${CONDA_PREFIX}/bin/java" ]; then
    log_info "Adding openjdk 8 to the environment ..."
    conda install -y -n "$ENV_NAME" "${CHANNEL_ARGS[@]}" "openjdk=8"
fi
export JAVA_HOME="${CONDA_PREFIX}"
export PATH="${CONDA_PREFIX}/bin:${PATH}"
JAVA_VER="$("${CONDA_PREFIX}/bin/java" -version 2>&1 | head -n1)"
case "$JAVA_VER" in
    *\"1.8*) log_success "Java: ${JAVA_VER}" ;;
    *) fail "Expected JDK 8 in the env, got: ${JAVA_VER}" ;;
esac

# ------------------------------------------------------------------------------
# Environment variables, wired into `conda activate`
# ------------------------------------------------------------------------------
# WHY: jarvis/stark_tech/env/malmo.py:97 reads os.environ['TMPDIR'] *unguarded*, so
# an unset TMPDIR is an instant KeyError. The README says to export it by hand;
# doing it from an activate hook means it is simply always right.
ACTIVATE_D="${CONDA_PREFIX}/etc/conda/activate.d"
DEACTIVATE_D="${CONDA_PREFIX}/etc/conda/deactivate.d"
mkdir -p "$ACTIVATE_D" "$DEACTIVATE_D"

cat > "${ACTIVATE_D}/zz_jarvis.sh" <<'EOF'
#!/usr/bin/env bash
# Written by install_jarvis.sh
export JARVIS_OLD_JAVA_HOME="${JAVA_HOME:-}"
export JAVA_HOME="${CONDA_PREFIX}"
# malmo.py does os.environ['TMPDIR'] with no default.
export TMPDIR="${TMPDIR:-/tmp}"
# jarvis/mineclip/tokenization.py sets this too; exporting early silences the
# HuggingFace fork warning during model load.
export TOKENIZERS_PARALLELISM="false"
# Keep the numpy<2 / httpx<0.28 guardrails in force for ad-hoc `pip install`s in
# this env - one unconstrained install is enough to break torch or the planner.
if [ -f "${CONDA_PREFIX}/jarvis-pip-constraints.txt" ]; then
    export JARVIS_OLD_PIP_CONSTRAINT="${PIP_CONSTRAINT:-}"
    export PIP_CONSTRAINT="${CONDA_PREFIX}/jarvis-pip-constraints.txt"
fi
EOF

cat > "${DEACTIVATE_D}/zz_jarvis.sh" <<'EOF'
#!/usr/bin/env bash
if [ -n "${JARVIS_OLD_JAVA_HOME:-}" ]; then
    export JAVA_HOME="${JARVIS_OLD_JAVA_HOME}"
else
    unset JAVA_HOME
fi
unset JARVIS_OLD_JAVA_HOME

if [ -n "${JARVIS_OLD_PIP_CONSTRAINT:-}" ]; then
    export PIP_CONSTRAINT="${JARVIS_OLD_PIP_CONSTRAINT}"
else
    unset PIP_CONSTRAINT
fi
unset JARVIS_OLD_PIP_CONSTRAINT
EOF

export TMPDIR="${TMPDIR:-/tmp}"
export TOKENIZERS_PARALLELISM="false"
mkdir -p "${TMPDIR}"
log_success "JAVA_HOME / TMPDIR / TOKENIZERS_PARALLELISM wired into 'conda activate ${ENV_NAME}'."

# ==============================================================================
# 5. Repository
# ==============================================================================
log_step "Step 5/9  Repository layout"

# This script ships inside the JARVIS-1 checkout; anchor everything to it rather
# than cloning, so local modifications are never clobbered.
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ -f "${REPO_DIR}/pyproject.toml" ] && [ -d "${REPO_DIR}/jarvis" ] \
    || fail "install_jarvis.sh must live in the JARVIS-1 repository root (no pyproject.toml/jarvis found in ${REPO_DIR})."
cd "$REPO_DIR"
mkdir -p "${REPO_DIR}/logs"
log_info "Repository: ${REPO_DIR}"

# ==============================================================================
# 6. Python dependencies
# ==============================================================================
log_step "Step 6/9  Python dependencies"

python -m pip install --upgrade pip setuptools wheel >/dev/null

# WHY a constraint file rather than a one-off `pip install "numpy<2"`: torch
# 2.2.1 is compiled against the NumPy 1.x ABI, and jarvis/stark_tech leans on
# np.unicode_ / gym 0.23.1 leans on np.bool8, both deleted in NumPy 2. A plain
# pin does not hold - the very next `pip install opencv-python` resolves 4.12,
# which *requires* numpy>=2, and quietly upgrades it back out from under torch.
# PIP_CONSTRAINT applies to every resolve below, so pip backtracks to an OpenCV
# that can live with NumPy 1 instead.
CONSTRAINTS="${CONDA_PREFIX}/jarvis-pip-constraints.txt"
cat > "$CONSTRAINTS" <<'EOF'
# Written by install_jarvis.sh - see the WHY notes there before editing.
numpy<2
# openai==1.16.0 (pinned by pyproject.toml) passes proxies= to httpx.Client,
# which httpx 0.28 removed. Constructing OpenAI() then raises TypeError at
# import time in jarvis/assembly/base.py, before anything else can run.
httpx<0.28
EOF
export PIP_CONSTRAINT="$CONSTRAINTS"

python -m pip install "numpy<2"

if [ "$TORCH_FLAVOR" = "cuda" ]; then
    log_info "Installing torch 2.2.1 (CUDA 12.1 wheels) ..."
    python -m pip install torch==2.2.1 torchvision==0.17.1 --index-url https://download.pytorch.org/whl/cu121
else
    log_info "Installing torch 2.2.1 (CPU wheels) ..."
    python -m pip install torch==2.2.1 torchvision==0.17.1 --index-url https://download.pytorch.org/whl/cpu
fi

# WHY: av==11.0.0 (pinned by pyproject.toml) publishes an sdist and no wheels
# whatsoever, so this is always a source build against the system FFmpeg. Check
# the headers first - the alternative is several screens of C compiler errors.
log_info "Installing av==11.0.0 (compiled against the system FFmpeg) ..."
if ! pkg-config --exists libavformat libavcodec libavutil libswscale libswresample libavdevice libavfilter 2>/dev/null; then
    log_warning "FFmpeg development headers not found via pkg-config; the av build will probably fail."
    log_warning "Install them with: sudo apt-get install pkg-config libavformat-dev libavcodec-dev libavdevice-dev libavutil-dev libavfilter-dev libswscale-dev libswresample-dev"
fi
python -m pip install "av==11.0.0" || fail "Building av==11.0.0 failed - see the compiler output above. It needs the libav*-dev packages listed in step 2."

# README step: install JARVIS-1 itself (pulls the pyproject dependencies).
log_info "Installing jarvisbase in editable mode ..."
python -m pip install -e .

# WHY: everything below is imported by the offline-evaluation path but is absent
# from pyproject.toml, so a plain `pip install -e .` produces an env that dies one
# ImportError at a time. Grouped by what drags them in.
log_info "Installing the runtime dependencies missing from pyproject.toml ..."
python -m pip install \
    "opencv-python" \
    "Pillow" \
    "tqdm" \
    "requests" \
    "gdown" \
    `# jarvis/assembly (LLM planner); see the httpx note in the constraints file` \
    "httpx<0.28" \
    `# jarvis/stark_tech (Malmo/MineRL-derived Minecraft bridge)` \
    "coloredlogs" \
    "psutil" \
    "daemoniker" \
    "lxml" \
    "xmltodict" \
    "Pyro4" \
    "Jinja2" \
    `# jarvis/arm + jarvis/steveI (VPT policy)` \
    "efficientnet-pytorch" \
    "dm-tree" \
    "einops" \
    "ipdb" \
    `# jarvis/mineclip (MineCLIP reward/embedding model)` \
    "kornia" \
    `# WHY the ceiling: transformers 5.x requires torch >= 2.5 and, on torch` \
    `# 2.2.1, disables its torch backend entirely - AutoModel then vanishes and` \
    `# jarvis/mineclip/tokenization.py fails at import.` \
    "transformers<4.50" \
    "ftfy" \
    "regex"

# WHY: MineCLIP's temporal aggregator does `from x_transformers.x_transformers import *`
# and builds Encoder(ff_glu=, ff_swish=, attn_one_kv_head=, rel_pos_bias=).
# Those kwargs were removed after 0.27.x, and the attn.pth checkpoint's parameter
# names only line up with that layout, so this pin is load-bearing.
python -m pip install "x-transformers==0.27.1"

# WHY: jarvis/arm/utils/vpt_lib/policy.py imports `clip`. That is OpenAI's CLIP,
# which is GitHub-only - the `clip` name on PyPI is an unrelated package.
if python -c "import clip" >/dev/null 2>&1; then
    log_info "OpenAI CLIP already present."
else
    log_info "Installing OpenAI CLIP from GitHub ..."
    python -m pip install --no-deps "git+https://github.com/openai/CLIP.git"
fi

# WHY: jarvis/mineclip/tokenization.py calls AutoTokenizer.from_pretrained(
# "openai/clip-vit-base-patch16") the first time a text prompt is encoded, i.e.
# in the middle of the first evaluation run. Warming the HuggingFace cache here
# keeps that failure (or a stall) out of the run itself.
log_info "Pre-fetching the CLIP tokenizer into the HuggingFace cache ..."
python - <<'PY' || log_warning "Could not pre-fetch the CLIP tokenizer; it will be downloaded on first run (needs network)."
from transformers import AutoTokenizer
AutoTokenizer.from_pretrained("openai/clip-vit-base-patch16")
print("cached openai/clip-vit-base-patch16")
PY

log_success "Python dependencies installed."

# ==============================================================================
# 7. MCP-Reborn (the Minecraft client JARVIS-1 drives)
# ==============================================================================
log_step "Step 7/9  MCP-Reborn"

MCP_DIR="${REPO_DIR}/jarvis/stark_tech/MCP-Reborn"
MCP_JAR="$(ls "${MCP_DIR}"/build/libs/*.jar 2>/dev/null | head -n1 || true)"

if [ "$DO_MCP" = false ]; then
    log_info "--skip-mcp given."
elif [ -n "$MCP_JAR" ] && [ "$FORCE_MCP" = false ]; then
    # WHY: prepare_mcp.py -> scripts/setup_mcp.sh starts with `rm -rf MCP-Reborn`
    # and re-clones from GitHub. Running it over a good build throws away a
    # 20-40 minute gradle job (and any local patches) for nothing.
    log_success "Already built: ${MCP_JAR#$REPO_DIR/}  (--force-mcp to rebuild)"
else
    command -v git   >/dev/null 2>&1 || fail "git is required to build MCP-Reborn."
    command -v patch >/dev/null 2>&1 || fail "patch is required by scripts/patch_mcp.sh."
    log_info "Building MCP-Reborn 1.16.5 via prepare_mcp.py (clone + patch + gradle shadowJar)."
    log_info "This downloads the Minecraft assets and takes a while - keep the network up."
    python prepare_mcp.py || fail "prepare_mcp.py failed. Check the gradle output above; re-run with --force-mcp."
    MCP_JAR="$(ls "${MCP_DIR}"/build/libs/*.jar 2>/dev/null | head -n1 || true)"
    [ -n "$MCP_JAR" ] || fail "prepare_mcp.py finished but produced no jar under ${MCP_DIR}/build/libs."
    log_success "Built ${MCP_JAR#$REPO_DIR/}"
fi

# ==============================================================================
# 8. Pre-trained weights
# ==============================================================================
log_step "Step 8/9  STEVE-1 / VPT / MineCLIP weights"

if [ "$DO_WEIGHTS" = false ]; then
    log_info "--skip-weights given."
elif [ -f "${REPO_DIR}/download_weights.sh" ]; then
    # download_weights.sh resumes (wget -nc / gdown --continue), so re-running is cheap.
    bash "${REPO_DIR}/download_weights.sh" \
        || log_warning "Weight download reported errors (Google Drive rate-limits are common). Re-run ./download_weights.sh."
else
    log_warning "download_weights.sh not found. Fetch the STEVE-1 weights by hand into jarvis/steveI/weights/."
fi

# ------------------------------------------------------------------------------
# LLM credentials
# ------------------------------------------------------------------------------
# WHY: jarvis/assembly/base.py constructs OpenAI() at import time, so the planner
# needs OPENAI_API_KEY (and OPENAI_BASE_URL for an OpenAI-compatible provider)
# present in the environment before anything is imported.
if [ ! -f "${REPO_DIR}/.env" ] && [ -f "${REPO_DIR}/.env.example" ]; then
    cp "${REPO_DIR}/.env.example" "${REPO_DIR}/.env"
    log_warning "Created .env from .env.example - put your real API key in it before running."
fi

# ==============================================================================
# 9. Verification
# ==============================================================================
log_step "Step 9/9  Verifying the installation"

VERIFY_OK=true

python - <<'PY' || VERIFY_OK=false
import sys, importlib

failed = []
for mod in [
    "torch", "torchvision", "numpy", "cv2", "av", "gym", "gym3", "gymnasium",
    "hydra", "omegaconf", "rich", "openai", "clip", "x_transformers", "kornia",
    "einops", "transformers", "efficientnet_pytorch", "tree", "lxml",
    "xmltodict", "Pyro4", "psutil", "daemoniker", "coloredlogs", "jinja2",
]:
    try:
        importlib.import_module(mod)
    except Exception as exc:
        failed.append(f"{mod}: {exc}")

if failed:
    print("Third-party imports that failed:", file=sys.stderr)
    for f in failed:
        print("  -", f, file=sys.stderr)
    sys.exit(1)

import torch, numpy
print(f"torch {torch.__version__} (CUDA available: {torch.cuda.is_available()}), numpy {numpy.__version__}")
PY

python - <<'PY' || VERIFY_OK=false
# The real test: the offline-evaluation import chain, which pulls in the
# Minecraft bridge, the VPT policy and MineCLIP.
from jarvis.assembly.marks import MarkI
from jarvis.stark_tech.env_interface import MinecraftWrapper
from jarvis.assembly.core import get_skill
print("jarvis import chain OK (MarkI, MinecraftWrapper, get_skill)")
PY

if [ -z "${DISPLAY:-}" ]; then
    if command -v xvfb-run >/dev/null 2>&1; then
        log_info "No DISPLAY set - use xvfb-run (or ./run_evaluation.sh, which does it for you)."
    else
        log_warning "No DISPLAY and no xvfb-run: the Minecraft client will not be able to open a window."
        VERIFY_OK=false
    fi
else
    log_info "DISPLAY=${DISPLAY} - the Minecraft window will open on your desktop."
fi

if [ "$VERIFY_OK" = true ]; then
    log_success "Verification passed."
else
    log_error "Verification found problems - see the messages above."
fi

# ------------------------------------------------------------------------------
# Optional smoke test: the parts imports alone cannot prove.
# ------------------------------------------------------------------------------
if [ "$SMOKE_TEST" = true ] && [ "$VERIFY_OK" = true ]; then
    log_step "Smoke test  Loading weights and booting Minecraft"

    # Loading the checkpoints is the only thing that proves the x-transformers
    # pin still matches the shipped attn.pth parameter names.
    log_info "Loading MineCLIP / STEVE-1 prior / VPT on CPU ..."
    python - <<'PY' || VERIFY_OK=false
from jarvis.steveI.steveI_lib.config import MINECLIP_CONFIG, PRIOR_INFO
from jarvis.steveI.path import (
    VPT_MODEL_PATH, VPT_WEIGHT_PATH, PRIOR_WEIGHT_PATH, MINECLIP_WEIGHT_PATH,
)
import jarvis.steveI.steveI_lib.mineclip_code.load_mineclip as load_mineclip
from jarvis.steveI.steveI_lib.data.text_alignment.vae import load_vae_model
from jarvis.steveI.steveI_lib.utils.mineclip_agent_env_utils import make_agent

cfg = dict(MINECLIP_CONFIG)
cfg["ckpt"] = dict(cfg["ckpt"]); cfg["ckpt"]["path"] = str(MINECLIP_WEIGHT_PATH)
load_mineclip.load(cfg, device="cpu")
print("  MineCLIP OK")

prior = dict(PRIOR_INFO); prior["model_path"] = str(PRIOR_WEIGHT_PATH)
load_vae_model(prior, device="cpu")
print("  STEVE-1 prior OK")

make_agent(VPT_MODEL_PATH, VPT_WEIGHT_PATH, cond_scale=6.0, device="cpu")
print("  VPT / STEVE-1 policy OK")
PY

    # Boots the real MCP-Reborn client: exercises JAVA_HOME, TMPDIR, the shadow
    # jar, the Malmo socket handshake and the OpenGL/Xvfb context in one go.
    log_info "Booting a headless Minecraft instance (this takes a few minutes) ..."
    SMOKE_PY="$(mktemp)"
    cat > "$SMOKE_PY" <<'PY'
from jarvis.stark_tech.env_interface import MinecraftWrapper
env = MinecraftWrapper("demo")
obs, info = env.reset()
env.step(env.noop_action())
env.close()
print("  Minecraft booted, reset and stepped OK")
PY
    if command -v xvfb-run >/dev/null 2>&1; then
        timeout 900 xvfb-run -a -s "-screen 0 1024x768x24" python "$SMOKE_PY" || VERIFY_OK=false
    else
        timeout 900 python "$SMOKE_PY" || VERIFY_OK=false
    fi
    rm -f "$SMOKE_PY"

    [ "$VERIFY_OK" = true ] && log_success "Smoke test passed." || log_error "Smoke test failed."
fi

# ==============================================================================
# Summary
# ==============================================================================
echo
echo -e "${BOLD}${GREEN}JARVIS-1 installation finished.${NC}"
cat <<EOF

  Activate:   conda activate ${ENV_NAME}
              source ${REPO_DIR}/.env          # OPENAI_API_KEY / OPENAI_BASE_URL / TMPDIR

  Run:        ./run_evaluation.sh --task_name iron_pickaxe --time 10
    headed    python offline_evaluation.py --task_name iron_pickaxe --time 10
    headless  xvfb-run -a python offline_evaluation.py --task_name iron_pickaxe --time 10

  Check:      ./install_jarvis.sh --skip-apt --skip-weights --smoke-test
              loads the weights and boots a headless Minecraft instance.

  Re-runs of this script are safe: an existing env is reused, a built
  MCP-Reborn jar is kept, and downloaded weights are resumed, not refetched.

EOF

[ "$VERIFY_OK" = true ] || exit 1
