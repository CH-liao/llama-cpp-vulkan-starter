# llama.cpp Vulkan Starter (Windows + Intel Arc GPU Local LLM Setup)

A clean, beginner-friendly starter kit for running local Large Language Models (LLMs) on **Windows laptops without a discrete NVIDIA GPU** (such as Intel Arc integrated graphics or AMD GPUs).  
Powered by the **Vulkan GPU backend** of [`llama.cpp`](https://github.com/ggml-org/llama.cpp), this setup runs quantized 4-bit models (e.g., `Qwen2.5-7B-Instruct`) completely offline—no Linux, WSL2, or CUDA required—providing both a built-in Web Chat UI and an OpenAI-compatible local API.

---

## Verified Hardware & Benchmark Environment

| Component | Tested Specification / Result |
| :--- | :--- |
| **CPU** | Intel Core Ultra 9 185H (16 Cores / 22 Threads) |
| **System RAM** | 32 GB |
| **GPU** | Intel Arc Graphics (iGPU via Vulkan backend) |
| **Inference Engine** | `llama.cpp` Windows Vulkan prebuilt (`b13710-bin-win-vulkan-x64`) |
| **Tested Model** | `bartowski/Qwen2.5-7B-Instruct-GGUF:Q4_K_M` (~`4.68 GB`) |
| **Shared GPU Memory Used** | ~`6547.1 MB` (~`6.39 GB`, including weights and KV Cache) |
| **Peak Compute Load (`engtype_compute`)** | **`98.8% - 99.5%`** sustained (confirmed full Vulkan GPU offload) |

---

## Project Structure

```text
llama-cpp-vulkan-starter/
├── .gitignore          # Excludes large .gguf weights, .exe/.dll binaries, and virtualenvs
├── README.md           # Project overview, setup guide, and hardware telemetry notes
├── requirements.txt    # Python dependencies (openai SDK)
├── ai.cmd              # Ultra-short launcher (.\ai) that starts the server and auto-opens the Web UI
├── start_server.ps1    # PowerShell launcher with device listing and custom flag support
├── test_local_llm.py   # Streaming Python client using the OpenAI-compatible local endpoint
└── monitor_gpu.ps1     # Real-time Windows Performance Counter monitor for GPU Compute load
```

> **Why are `.gguf` model weights and `llama-server.exe` excluded from this repository?**  
> GitHub enforces a strict **100 MiB** per-file push limit (and Git LFS caps free accounts at **2 GB** per file). Following standard ML engineering practice, **source code and automation scripts live on GitHub**, while model weights are fetched and cached automatically from Hugging Face via `llama-server -hf`.

---

## Quick Start (Windows)

### 1. Download `llama.cpp` (Windows Vulkan Prebuilt)

1. Go to the official [ggml-org/llama.cpp Releases](https://github.com/ggml-org/llama.cpp/releases) page.
2. Download the latest archive matching **`llama-bXXXX-bin-win-vulkan-x64.zip`**.
3. Extract the contents directly into `C:\llama.cpp` (confirm `llama-cli.exe` and `llama-server.exe` sit directly inside `C:\llama.cpp`).

### 2. Launch the Local AI & Auto-Open the Web UI (`.\ai`)

Open PowerShell or Command Prompt in this repository directory and run:

```powershell
.\ai
```

*(In Command Prompt, just type `ai`, or double-click `ai.cmd` in File Explorer.)*

* Automatically locates `llama-server.exe` in the current folder, `%LLAMA_DIR%`, or `C:\llama.cpp`.
* On the first run, `llama-server` downloads and caches `Qwen2.5-7B-Instruct-Q4_K_M.gguf` (~`4.68 GB`) from Hugging Face. Subsequent launches start almost immediately from cache.
* Polls `http://127.0.0.1:8080/health` in the background and **automatically opens http://127.0.0.1:8080 in your default browser** as soon as the model finishes loading.
* Press **`Ctrl + C`** in the terminal window when done to stop the server and release memory.
* To temporarily try another Hugging Face GGUF model, pass it as an argument:
  ```powershell
  .\ai bartowski/Llama-3.2-3B-Instruct-GGUF:Q4_K_M
  ```

*(Alternative: You can also use `.\start_server.ps1 -Port 8080` if you prefer PowerShell with explicit parameters and Vulkan device enumeration.)*

### 3. Call the Local API from Python

Open a second terminal window, install the OpenAI Python SDK, and run the streaming client:

```powershell
pip install -r requirements.txt
python .\test_local_llm.py "Explain time complexity in one sentence."
```

### 4. Monitor Real-Time GPU Compute Utilization

While the model is actively generating tokens, run the monitor script in another PowerShell window to inspect shared GPU memory and `engtype_compute` utilization:

```powershell
.\monitor_gpu.ps1 -Samples 5 -IntervalSec 1
```

*(Tip: In Windows `Task Manager` -> `Performance` -> `GPU 0`, switch one of the engine graphs to `Compute` to watch the 60-second utilization curve live.)*

---

## Acknowledgments

* [ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp) (MIT License)
* [Qwen/Qwen2.5-7B-Instruct](https://huggingface.co/Qwen/Qwen2.5-7B-Instruct) (Apache 2.0 License)
* [bartowski/Qwen2.5-7B-Instruct-GGUF](https://huggingface.co/bartowski/Qwen2.5-7B-Instruct-GGUF) (imatrix GGUF quantizations)
