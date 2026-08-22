# JARVIS-1: Open-World Multi-task Agents with Memory-Augmented Multimodal Language Models

<div align="center">

[[Website]](http://craftjarvis-jarvis1.github.io/)
[[Paper]](https://arxiv.org/abs/2311.05997)
[[Twitter]](https://twitter.com/jeasinema/status/1723900032653643796)

![](assets/jarvis.gif)

</div>

## Abstract 

Achieving human-like planning and control with multimodal observations in an open world is a key milestone for more functional generalist agents. We introduce **JARVIS-1**, an open-world agent that can perceive multimodal input (visual observations and human instructions), generate sophisticated plans, and perform embodied control, all within the popular yet challenging open-world Minecraft universe. Specifically, we develop **JARVIS-1** on top of pre-trained multimodal language models, which map visual observations and textual instructions to plans. The plans will be ultimately dispatched to the goal-conditioned controllers. We outfit **JARVIS-1** with a multimodal memory, which facilitates planning using both pre-trained knowledge and its actual game survival experiences. **JARVIS-1** is the existing most general agent in Minecraft, capable of completing over 200 different tasks using control and observation space similar to humans. These tasks range from short-horizon tasks, e.g., "chopping trees" to long-horizon tasks, e.g., "obtaining a diamond pickaxe". **JARVIS-1** performs exceptionally well in short-horizon tasks, achieving nearly perfect performance. In the classic long-term task of ObtainDiamondPickaxe, **JARVIS-1** surpasses the reliability of current state-of-the-art agents by 5 times and can successfully complete longer-horizon and more challenging tasks.

## Agent Playing Videos
We list a series of videos showing **JARVIS-1** playing Minecraft. You can find the videos on our [Project Page](http://craftjarvis-jarvis1.github.io/).

## Installation

This project is intended for running on Linux only (developed and tested on Ubuntu 24.04 LTS,
x86_64). Support for other platforms is not provided.

Everything — system packages, Miniconda, the `jarvis` conda env with Python 3.10 and OpenJDK 8,
PyTorch, the Python dependencies, the MCP-Reborn 1.16.5 build, and all pre-trained weights
(VPT, STEVE-1, MineCLIP) — is installed by a single script:

```bash
chmod +x install_jarvis.sh download_weights.sh run_evaluation.sh
./install_jarvis.sh
```

Re-running is safe: an existing conda env is reused, an already-built MCP-Reborn jar is kept, and
weight downloads resume rather than restart. Use `--clean` to delete the `jarvis` conda env and
build it from scratch instead. `./install_jarvis.sh --help` lists the flags — `--skip-apt`,
`--skip-mcp`, `--skip-weights`, `--clean` (alias `--recreate-env`), `--cpu`/`--cuda`, and
`--smoke-test`.

See [SETUP_GUIDE.md](./SETUP_GUIDE.md) for what the installer does step by step, the version pins
that matter, and troubleshooting.

## Configuration

JARVIS-1 uses an OpenAI-compatible chat model for planning and skill selection. Configuration
lives in a `.env` file in the repository root; the installer copies [`.env.example`](./.env.example)
to `.env` for you if one does not already exist:

```bash
export OPENAI_BASE_URL="https://openrouter.ai/api/v1"   # any OpenAI-compatible provider
export OPENAI_API_KEY="sk-your-actual-api-key-here"
export TMPDIR="/tmp"
```

`./run_evaluation.sh` sources `.env` before starting the run, so you do not need to export
anything by hand. The client is constructed at import time, so these variables must be set before
the process starts.

## Usage

### Offline Evaluation with fixed memory

Use the [`run_evaluation.sh`](./run_evaluation.sh) helper. It activates the `jarvis` conda env,
sets `JAVA_HOME`/`TMPDIR`, sources `.env`, and picks a display — running under `xvfb-run`
automatically when no `DISPLAY` is set, so the same command works on a desktop and on a headless
server. Any arguments are passed straight through to `offline_evaluation.py`:

```bash
./run_evaluation.sh --task_name iron_pickaxe --time 10
```

`--task_name` accepts any task configured in `jarvis/assets/memory.json` (e.g. `crafting_table`,
`wooden_pickaxe`, `stone_pickaxe`, `furnace`, `torch`, `iron_pickaxe`); `--time` is the evaluation
budget in minutes.

<aside>
Now we only release the `offline_evaluation` code, i.e., you can use it to evaluate the JARVIS-1 agent on the fixed memory. We will release the `online_evaluation` code soon, i.e., you can use it to evaluate the JARVIS-1 agent on the growing memory.
</aside>

### Learning with dynamic memory (Coming Soon)

Self-improving JARVIS-1 with a growing memory (`learning.py`) is not released yet.

## Differences from the Original JARVIS-1

- Remove the `self-check` module for efficient planning.
- Current multimodal memory in `assets/memory.json` file is not complete. We remove the multimodal `state` and `action` sequence, which will be released in the future. 
- The `multimodal descriptor` and the `multimodel retrieval` is not released yet. So you can only experience the language model part of JARVIS-1 now.

## To-Do
- [ ] Release `multimodal descriptor` to enable JARVIS-1 to understand the visual world. We plan to upload the `multimodal memory` on huggingface.
- [ ] Release `learning.py` to enables self-improving JARVIS-1 with growing memory.

## Related Projects

**JARVIS-1** is built upon several projects in Minecraft. Here are some related projects that you may be interested in:

- [STEVE-1](https://github.com/Shalev-Lifshitz/STEVE-1) is an instruction-tuned Video Pretraining (VPT) model for Minecraft. We use it as a part of controller in JARVIS-1.
- [Minedojo](https://github.com/MineDojo/MineDojo) is a simulator suite with 1000s of open-ended and language-prompted tasks built on the popular Minecraft game for embodied agent research.
- [MC-TextWorld](https://github.com/CraftJarvis/MC-TextWorld) is a text world environment for Minecraft. It is designed to be a benchmark for text-based agents. We use it in the early version of JARVIS-1 to accumulate language memory. 

## Check out our paper!
Our paper is available on [Arxiv](https://arxiv.org/pdf/2311.05997.pdf). Please cite our paper if you find **JARVIS-1** useful for your research:
```
@article{wang2023jarvis1,
    title   = {JARVIS-1: Open-World Multi-task Agents with Memory-Augmented Multimodal Language Models},
    author  = {Zihao Wang and Shaofei Cai and Anji Liu and Yonggang Jin and Jinbing Hou and Bowei Zhang and Haowei Lin and Zhaofeng He and Zilong Zheng and Yaodong Yang and Xiaojian Ma and Yitao Liang},
    year    = {2023},
    journal = {arXiv preprint arXiv: 2311.05997}
}
```
