# JARVIS-1 Installation & Configuration Guide

This guide details the complete installation process, system architecture, dependencies, and configuration steps for [JARVIS-1](https://github.com/CraftJarvis/JARVIS-1) on **Ubuntu 24.04 LTS (x86_64)**.

---

## 1. System Architecture & Prerequisites Overview

JARVIS-1 combines multimodal language model planning (via OpenAI models) with low-level embodied control in Minecraft 1.16.5. It relies on:
1. **Minecraft Engine & Malmo Interface (MCP-Reborn 1.16.5)**: Requires **OpenJDK 8 (Java 1.8.0)** and a functioning OpenGL graphics context (or **Xvfb** for headless environments).
2. **Python Environment**: **Python 3.10** is strictly required for compatibility with `gym==0.23.1`, `gym3==0.3.3`, `MineRL/MCP`, and PyTorch 2.2.1.
3. **Controller & Vision Models**:
   - **VPT (Video PreTraining)** 2x foundation model.
   - **STEVE-1** instruction-conditioned policy weights and prior model.
   - **MineCLIP** visual-language reward model.

---

## 2. Automated Installation

An all-in-one installation script [`install_jarvis.sh`](./install_jarvis.sh) is provided in the repository root.

### Running the Installation Script (from the repository root):
```bash
chmod +x install_jarvis.sh download_weights.sh run_evaluation.sh
./install_jarvis.sh
```

Re-running is safe: an existing conda env is reused, an already-built MCP-Reborn
jar is kept (rebuilding it means `rm -rf`-ing the working one), and weight
downloads resume rather than restart. Pass `--clean` to remove the `jarvis`
conda env first and rebuild it from scratch — useful when the env is wedged or
on the wrong Python version; it does not touch the MCP-Reborn build or the
downloaded weights. `./install_jarvis.sh --help` lists the flags — `--skip-apt`,
`--skip-mcp`, `--skip-weights`, `--clean` (alias `--recreate-env`),
`--cpu`/`--cuda`, and `--smoke-test`.

### What `install_jarvis.sh` does automatically:
1. **Host Verification**: Confirms Linux x86_64, checks free disk space, and detects NVIDIA GPU / CUDA availability.
2. **System Dependencies**: Installs the OpenGL/Mesa runtime, the X11 client libraries LWJGL dlopen()s at runtime, Xvfb, the FFmpeg development headers, and the build tools. Package names are filtered against `apt-cache policy` first, because `libgl1-mesa-glx` no longer exists on Noble and one uninstallable name aborts the whole `apt-get install`.
3. **Conda & OpenJDK 8 Setup**:
   - Downloads & installs Miniconda if not present in the user directory (`~/miniconda3`).
   - Creates the `jarvis` environment with `python=3.10` and `openjdk=8` from `conda-forge` (pinned with `--override-channels`, so the solve does not depend on the `defaults` channel and its ToS gate).
   - *Why Conda OpenJDK 8?* Ubuntu 24.04 (Noble Numbat) removed `openjdk-8` from standard apt repositories. Installing `openjdk=8` inside Conda guarantees complete portability without needing third-party apt PPAs or root access.
   - Verifies the environment really is on Python 3.10 and Java 1.8, and fails loudly if not.
   - Writes an `activate.d` hook exporting `JAVA_HOME`, `TMPDIR` and `TOKENIZERS_PARALLELISM`, so `conda activate jarvis` is all that is needed.
4. **PyTorch & Python Dependencies**:
   - Installs PyTorch 2.2.1 + TorchVision 0.17.1 (CUDA-enabled if GPU is found, otherwise CPU).
   - Installs core requirements (`gymnasium`, `gym==0.23.1`, `gym3==0.3.3`, `av==11.0.0`, `rich`, `hydra-core`, `openai`, `opencv-python`, `einops`, `kornia`, `transformers`, etc.).
   - Installs the runtime imports that `pyproject.toml` omits: `coloredlogs`, `psutil`, `daemoniker`, `lxml`, `xmltodict`, `Pyro4`, `Jinja2`, `dm-tree`, `efficientnet-pytorch`, `ftfy`, `gdown`.
   - Installs OpenAI `clip` from GitHub (the `clip` name on PyPI is a different package).
   - Applies a pip constraints file — see [Version pins that matter](#6-version-pins-that-matter) below.
   - Installs `jarvisbase` in editable mode (`pip install -e .`).
   - Warms the HuggingFace cache with `openai/clip-vit-base-patch16`, which MineCLIP otherwise downloads mid-run.
5. **Minecraft Coding Pack (MCP-Reborn) Compilation**:
   - Clones MCP-Reborn 1.16.5, applies JARVIS-1 patches, downloads Minecraft assets, and builds `shadowJar`.
6. **Pre-trained Model Weights**:
   - Downloads VPT foundation weights, STEVE-1 weights, MineCLIP weights, prior models, and visual prompt embeddings into `jarvis/steveI/weights` and `jarvis/steveI/data`.
7. **Verification**: Imports the whole offline-evaluation chain (`MarkI`, `MinecraftWrapper`, `get_skill`). With `--smoke-test`, it additionally loads MineCLIP / the STEVE-1 prior / the VPT policy and boots a headless Minecraft instance.

---

## 3. Manual Configurations (When & How to Configure)

We have automated almost everything, but the following configurations may require user attention:

### 1. LLM API Key (Required for Skill Selection)
JARVIS-1 uses an OpenAI-compatible chat model for language planning and skill selection.
The installer copies `.env.example` to `.env` if you do not have one; fill in your key and source it:
```bash
# .env
export OPENAI_API_KEY="sk-your-actual-api-key-here"
export OPENAI_BASE_URL="https://openrouter.ai/api/v1"   # any OpenAI-compatible provider
export TMPDIR="/tmp"
```
`./run_evaluation.sh` sources `.env` for you.

> [!NOTE]
> `jarvis/assembly/base.py` constructs the `OpenAI()` client at **import** time, so these
> variables have to be set before the process starts, not after. Plans for tasks in
> `jarvis/assets/memory.json` are cached, but `get_skill()` still calls the model on
> every `mine` subgoal, so offline evaluation needs a working key too.

### 2. Headless Display (Xvfb)
When running on a headless cloud server or terminal session without a physical display:
- Use `xvfb-run` to emulate an X11 display.
- Example:
  ```bash
  xvfb-run -a -s "-screen 0 1024x768x24" python offline_evaluation.py --task iron_pickaxe --time 10
  ```
- Or simply run the helper script:
  ```bash
  ./run_evaluation.sh --task iron_pickaxe --time 10
  ```

### 3. GPU Allocation
If your system has multiple GPUs, specify the target GPU using:
```bash
export CUDA_VISIBLE_DEVICES=0
```

---

## 4. Running JARVIS-1

### Step 1: Activate Environment
```bash
conda activate jarvis
```

### Step 2: Run Offline Task Evaluation
```bash
# Evaluate obtaining an iron pickaxe
python offline_evaluation.py --task_name iron_pickaxe --time 10

# Or run with the runner script:
./run_evaluation.sh --task_name iron_pickaxe --time 10
```

Supported evaluation tasks include:
- `iron_pickaxe`
- `crafting_table`
- `wooden_pickaxe`
- `stone_pickaxe`
- `furnace`
- `torch`
- (and 200+ Minecraft tasks configured in `jarvis/assets/memory.json`)

---

## 5. Troubleshooting & FAQ

- **Error: `JAVA_HOME is not set and no 'java' command could be found`**:
  Make sure the conda environment is active (`conda activate jarvis`). The environment contains `openjdk=8` and sets `JAVA_HOME=$CONDA_PREFIX`.
- **Error: `OpenGL.error.NullFunctionError: Attempt to call an undefined function...`** or an
  `UnsatisfiedLinkError` from LWJGL: install the Mesa runtime, the X11 client libraries and Xvfb
  (`libgl1`, `libglx-mesa0`, `libgl1-mesa-dri`, `libxcursor1`, `libxrandr2`, `libxinerama1`,
  `libxi6`, `libxxf86vm1`, `xvfb`) and run under `xvfb-run -a`. Note `libgl1-mesa-glx` is gone
  from Ubuntu 24.04 — `libgl1` + `libglx-mesa0` replace it.
- **`KeyError: 'TMPDIR'`**: `jarvis/stark_tech/env/malmo.py` reads `os.environ['TMPDIR']` with no
  default. `conda activate jarvis` sets it via the installer's `activate.d` hook; otherwise
  `export TMPDIR=/tmp`.
- **Google Drive Rate Limit during weight download**:
  If `gdown` encounters rate limits, re-run `./download_weights.sh` or download the weights manually into `jarvis/steveI/weights/`.

---

## 6. Version Pins That Matter

These are the pins the installer applies on top of `pyproject.toml`. Each one fixes a failure
that only shows up because the upstream project was pinned to a 2024-era dependency set.

| Pin | Why |
| --- | --- |
| `python==3.10` | `av==11.0.0` and `gym==0.23.1` have no support outside 3.10 here. A 3.11+/3.12 env installs and then fails at runtime. |
| `numpy<2` (constraint) | torch 2.2.1 is compiled against the NumPy 1.x ABI; `jarvis/stark_tech/herobraine/hero/spaces.py` uses `np.unicode_` and gym 0.23.1 uses `np.bool8`, both deleted in NumPy 2. Enforced as a pip **constraint**, because a plain pin gets undone by `opencv-python` 4.12, which requires `numpy>=2`. |
| `httpx<0.28` (constraint) | `openai==1.16.0` passes `proxies=` to `httpx.Client`, removed in httpx 0.28. Without it, importing `jarvis.assembly.base` raises `TypeError`. |
| `transformers<4.50` | transformers 5.x requires torch >= 2.5 and silently disables its torch backend on 2.2.1, so `AutoModel` disappears and `jarvis/mineclip/tokenization.py` fails to import. |
| `x-transformers==0.27.1` | MineCLIP's temporal aggregator builds `Encoder(ff_glu=, ff_swish=, attn_one_kv_head=, rel_pos_bias=)`; those kwargs were dropped after 0.27.x, and the shipped `attn.pth` parameter names only match that layout. |
| `av==11.0.0` from source | This release publishes an sdist and **no wheels at all**, so it always compiles against the system FFmpeg — hence the `libav*-dev` packages in step 2. |
