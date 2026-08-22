#!/usr/bin/env bash
# ==============================================================================
# JARVIS-1 Evaluation Runner Script
# Supports automatic headless Xvfb display management and environment activation.
# ==============================================================================

set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Activate Conda environment if available
if command -v conda &> /dev/null; then
    eval "$(conda shell.bash hook)"
    conda activate jarvis || true
elif [ -f "$HOME/miniconda3/bin/conda" ]; then
    eval "$($HOME/miniconda3/bin/conda shell.bash hook)"
    conda activate jarvis || true
fi

# Ensure TMPDIR and JAVA_HOME are set
export TMPDIR="${TMPDIR:-/tmp}"
if [ -n "${CONDA_PREFIX:-}" ] && [ -d "${CONDA_PREFIX}/bin" ]; then
    export JAVA_HOME="${CONDA_PREFIX}"
    export PATH="${CONDA_PREFIX}/bin:${PATH}"
fi

# Load environment overrides (API keys, TMPDIR) from .env next to this script
if [ -f "${SCRIPT_DIR}/.env" ]; then
    # shellcheck disable=SC1091
    source "${SCRIPT_DIR}/.env"
fi

# Check for OpenAI API key
if [ -z "${OPENAI_API_KEY:-}" ]; then
    echo "[WARNING] OPENAI_API_KEY is not set. If planning relies on GPT-4 / GPT-3.5, set export OPENAI_API_KEY='your-key'."
fi

# This script lives in the JARVIS-1 repository root; run the evaluation from there.
cd "${SCRIPT_DIR}"
EVAL_SCRIPT="offline_evaluation.py"
if [ ! -f "${EVAL_SCRIPT}" ]; then
    echo "[ERROR] Could not find ${EVAL_SCRIPT} next to this script. This script must live in the JARVIS-1 repository root."
    exit 1
fi

echo "=========================================================="
echo "Starting JARVIS-1 Offline Evaluation..."
echo "Args: $@"
echo "=========================================================="

# Check if DISPLAY is available, otherwise use xvfb-run
if [ -z "${DISPLAY:-}" ]; then
    echo "[INFO] No DISPLAY detected. Launching in headless mode using xvfb-run..."
    if command -v xvfb-run &> /dev/null; then
        exec xvfb-run -a -s "-screen 0 1024x768x24" python "${EVAL_SCRIPT}" "$@"
    else
        echo "[ERROR] xvfb-run is not installed. Please install xvfb (e.g. sudo apt install xvfb)."
        exit 1
    fi
else
    echo "[INFO] Using existing DISPLAY=${DISPLAY}"
    exec python "${EVAL_SCRIPT}" "$@"
fi
