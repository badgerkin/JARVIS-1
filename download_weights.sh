#!/usr/bin/env bash
# ==============================================================================
# JARVIS-1 Pre-trained Weights Downloader
# Fetches STEVE-1, VPT foundation models, MineCLIP weights, and dataset embeds.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# This script lives in the JARVIS-1 repository root.
BASE_DIR="${SCRIPT_DIR}/jarvis/steveI"

echo "Targeting weights directory: ${BASE_DIR}"

mkdir -p "${BASE_DIR}/weights/vpt"
mkdir -p "${BASE_DIR}/weights/mineclip"
mkdir -p "${BASE_DIR}/weights/steve1"
mkdir -p "${BASE_DIR}/data/visual_prompt_embeds"
mkdir -p "${BASE_DIR}/data/prior_dataset"

# Check if gdown and wget are installed
if ! command -v gdown &> /dev/null; then
    echo "gdown is not found. Please activate the jarvis conda environment or run 'pip install gdown'."
    exit 1
fi

if ! command -v wget &> /dev/null; then
    echo "wget is required to download VPT weights."
    exit 1
fi

echo "=========================================================="
echo "1. Downloading OpenAI VPT Foundation Models..."
echo "=========================================================="
wget -c -nc https://openaipublic.blob.core.windows.net/minecraft-rl/models/rl-from-foundation-2x.weights -P "${BASE_DIR}/weights/vpt" || true
wget -c -nc https://openaipublic.blob.core.windows.net/minecraft-rl/models/2x.model -P "${BASE_DIR}/weights/vpt" || true

echo "=========================================================="
echo "2. Downloading MineCLIP Weights..."
echo "=========================================================="
gdown https://drive.google.com/uc?id=1uaZM1ZLBz2dZWcn85rZmjP7LV6Sg5PZW -O "${BASE_DIR}/weights/mineclip/attn.pth" --continue || true

echo "=========================================================="
echo "3. Downloading STEVE-1 Weights..."
echo "=========================================================="
gdown https://drive.google.com/uc?id=1E3fd_-H1rRZqMkUKHfiMhx-ppLLehQPI -O "${BASE_DIR}/weights/steve1/steve1.weights" --continue || true

echo "=========================================================="
echo "4. Downloading STEVE-1 Prior Weights..."
echo "=========================================================="
gdown https://drive.google.com/uc?id=1OdX5wiybK8jALVfP5_dEo0CWm9BQbDES -O "${BASE_DIR}/weights/steve1/steve1_prior.pt" --continue || true

echo "=========================================================="
echo "5. Downloading Prior Dataset & Visual Embeddings..."
echo "=========================================================="
gdown https://drive.google.com/uc?id=18JKzIwHmFBrAjfiRNobtwkN7zhwQc7IO -O "${BASE_DIR}/data/prior_dataset/data.pkl" --continue || true

gdown https://drive.google.com/uc?id=1K--DOHMDKjtklTK6SbpH11wrI2j_61mu -O "${BASE_DIR}/data/visual_prompt_embeds.zip" --continue || true
if [ -f "${BASE_DIR}/data/visual_prompt_embeds.zip" ]; then
    unzip -o -q "${BASE_DIR}/data/visual_prompt_embeds.zip" -d "${BASE_DIR}/data" || true
fi

echo "=========================================================="
echo "Weights and embedding assets download complete."
echo "=========================================================="
