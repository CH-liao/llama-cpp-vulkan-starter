# llama.cpp Vulkan Starter (Windows + Intel Arc GPU Local LLM Setup)

A clean, hardened starter kit for running local Large Language Models (LLMs) on **Windows 10 / 11 (64-bit `x64`) laptops without a discrete NVIDIA GPU** (such as Intel Arc / Iris Xe integrated graphics or AMD Radeon GPUs).  
Powered by the **Vulkan GPU backend** of [`llama.cpp`](https://github.com/ggml-org/llama.cpp), this setup runs quantized 4-bit models (e.g., `Qwen2.5-7B-Instruct`) completely offline—no Linux, WSL2, or CUDA required—providing both a built-in Web Chat UI and an OpenAI-compatible local API.

---

## System Requirements & OS Compatibility

| Environment | Support Status | Notes |
| :--- | :---: | :--- |
| **Windows 10 / 11 (64-bit `x64`, any language)** | Supported | Works on English, Chinese, Japanese, and other localized Windows editions; requires GPU drivers with **Vulkan 1.2+** and recommended **16 GB+ RAM** for 7B Q4 models. |
| **Windows 10 / 11 (`x64`, CPU-only / no Vulkan GPU)** | Partial | Download `win-cpu-x64.zip` instead of `win-vulkan-x64.zip` and run `start_server.ps1 -GpuLayers 0`. |
| **Windows 11 on ARM (`ARM64`)** | Not Supported (as-is) | Requires an ARM64 build of `llama.cpp` rather than `win-vulkan-x64.zip`. |
| **Windows 7 / 8 / 8.1 or 32-bit (`x86`)** | Not Supported | Legacy OS and 32-bit architectures are unsupported by modern `llama.cpp`, Vulkan drivers, and Python 3.9+. |

### Verified Benchmark Environment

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
├── README.md           # Project overview, compatibility matrix, and setup guide
├── requirements.txt    # Python dependencies (openai, httpx)
├── ai.cmd              # Ultra-short zero-arg launcher (.\ai) with port check and auto-open Web UI
├── start_server.ps1    # Full-featured PowerShell launcher with strict validation and env-based API key support
├── test_local_llm.py   # UTF-8 safe, proxy-bypassing streaming Python client for the local OpenAI endpoint
└── monitor_gpu.ps1     # Locale-independent Windows CIM monitor for GPU memory and Compute utilization
```

> **Why are `.gguf` model weights and `llama-server.exe` excluded from this repository?**  
> GitHub enforces a strict **100 MiB** per-file push limit (and Git LFS caps free accounts at **2 GB** per file). Following standard ML engineering practice, **source code and automation scripts live on GitHub**, while model weights are fetched and cached automatically from Hugging Face via `llama-server -hf`.

---

## Quick Start (Windows 10 / 11 `x64`)

### 1. Download `llama.cpp` (Windows Vulkan Prebuilt)

1. Go to the official [ggml-org/llama.cpp Releases](https://github.com/ggml-org/llama.cpp/releases) page (always verify the publisher is `ggml-org`).
2. Select a trusted release and download its **`llama-bXXXX-bin-win-vulkan-x64.zip`** archive. Compare the output of `Get-FileHash -Algorithm SHA256 -LiteralPath .\llama-bXXXX-bin-win-vulkan-x64.zip` (use the actual filename) with the SHA-256 published for that exact asset. Stop if you cannot verify the digest.
3. Extract the verified contents directly into `C:\llama.cpp` (confirm `llama-cli.exe` and `llama-server.exe` sit directly inside `C:\llama.cpp`).

### 2. Launch the Local AI & Auto-Open the Web UI (`.\ai`)

Open PowerShell or Command Prompt in this repository directory and run:

```powershell
.\ai
```

*(In Command Prompt, just type `ai`, or double-click `ai.cmd` in File Explorer. Using `.cmd` works even on fresh Windows machines whose default PowerShell `ExecutionPolicy` is `Restricted`.)*

* Automatically locates `llama-server.exe` in the current folder, `%LLAMA_DIR%`, or `C:\llama.cpp`.
* Pre-checks port `8080` availability and validates configuration against strict allowlists.
* On the first run, `llama-server` downloads and caches `Qwen2.5-7B-Instruct-Q4_K_M.gguf` (~`4.68 GB`) from Hugging Face. Subsequent launches start almost immediately from cache.
* Polls `http://127.0.0.1:8080/health` in the background (bypassing system proxies, waiting up to 30 minutes for slow first-time downloads) and **automatically opens http://127.0.0.1:8080 in your default browser** as soon as the model is ready.
* Press **`Ctrl + C`** in the terminal window when done to stop the server and release memory.
* Optional environment overrides for `.\ai`:
  ```powershell
  # Verify setup without launching the model
  $env:LLAMA_CHECK_ONLY = "1"; .\ai; Remove-Item Env:LLAMA_CHECK_ONLY

  # Launch with another Hugging Face GGUF model or port
  $env:LLAMA_MODEL = "bartowski/Llama-3.2-3B-Instruct-GGUF:Q4_K_M"; .\ai
  ```

#### Alternative: Using `start_server.ps1` (Custom Model / Port / API Key)

On a fresh Windows installation, PowerShell blocks `.ps1` scripts by default (`ExecutionPolicy = Restricted`). Run with `-ExecutionPolicy Bypass` (no permanent system change needed):

```powershell
powershell -ExecutionPolicy Bypass -File .\start_server.ps1 -OpenBrowser
```

Or customize model, port, GPU layers, and authentication. In PowerShell, prompt for a key so it stays out of the command line and history. The example temporarily sets `LLAMA_API_KEY` and restores its previous value on exit.

```powershell
$previousKey = $env:LLAMA_API_KEY
$secret = Read-Host 'Server API key' -AsSecureString
try {
    if (!$secret.Length) { throw 'API key required' }
    $env:LLAMA_API_KEY = [System.Net.NetworkCredential]::new('', $secret).Password
    powershell -NoProfile -ExecutionPolicy Bypass -File .\start_server.ps1 -Model "bartowski/Llama-3.2-3B-Instruct-GGUF:Q4_K_M" -Port 8081
} finally {
    $env:LLAMA_API_KEY = $previousKey
    $secret.Dispose()
    Remove-Variable previousKey, secret
}
```

### 3. Call the Local API from Python

Open a second terminal window and use a dedicated Python 3.10+ environment for the hash-checked installation below. On Python 3.9, `pip install -r requirements.txt` remains available for compatibility, but cannot install AnyIO 4.14.2 or later with the relevant security fixes.

```powershell
python -m pip install -r requirements.lock
python .\test_local_llm.py "Explain time complexity in one sentence."
```

*(Optional environment overrides: `LOCAL_LLM_BASE_URL`, `LOCAL_LLM_MODEL`, `LOCAL_LLM_API_KEY`.)*

### 4. Monitor Real-Time GPU Compute Utilization

While the model is actively generating tokens, run the locale-independent monitor script in another terminal:

```powershell
powershell -ExecutionPolicy Bypass -File .\monitor_gpu.ps1 -Samples 5 -IntervalSec 1
```

*(Tip: In Windows `Task Manager` -> `Performance` -> `GPU 0`, switch one of the engine graphs to `Compute` to watch the 60-second utilization curve live.)*

---

## Security Notes

* **Loopback-Only by Default**: Both `ai.cmd` and `start_server.ps1` bind strictly to `127.0.0.1` so the inference server is unreachable from other devices on your Wi-Fi or LAN.
* **Batch, Script & Binary-Hijack Hardening**: `ai.cmd` ignores positional `%1`/`%*` CLI arguments (preventing `cmd.exe` quote-escape injection), prefers `C:\Windows\System32\...` for PowerShell and `C:\llama.cpp` over untrusted current working directories (preventing CWD binary planting and `$env:SystemRoot` pollution), blocks UNC/SMB network paths before filesystem access (preventing outbound NTLMv2 hash leaks), and verifies JSON `{"status":"ok"}` with redirects disabled on `/health` probes.
* **Canonical Host & Secret Isolation**: `start_server.ps1` rejects non-canonical IPv4 and scoped IPs (`0`, `2130706433`, `127.1`, `fe80::1%1`), `..` path traversal, and leading-dash model names. It resolves System32 via Win32 `SpecialFolder` APIs and passes the server key to `llama-server` through `LLAMA_API_KEY`. Its browser poller tracks the parent PID. Both launchers remove `LLAMA_API_KEY` from their background health checks.
* **Fail-Closed Client & Terminal Safety**: `test_local_llm.py` filters terminal escape sequences, rejects URLs with embedded credentials, and disables HTTP redirects. Remote HTTP is blocked even without a custom key. Explicitly setting `LOCAL_LLM_ALLOW_INSECURE_HTTP=1` exposes prompts and any key to anyone able to read that traffic.
* **LAN Exposure Protection**: Non-loopback addresses require a private key. If neither `LLAMA_API_KEY` nor `-ApiKey` supplies one, the launcher prompts for hidden input in an interactive PowerShell console. Press Enter to cancel. For `-CheckOnly` or unattended use, set `LLAMA_API_KEY` beforehand. Never type a key directly in a command. Set the client's `LOCAL_LLM_API_KEY` to match. The launcher uses HTTP. For remote access, keep the server on loopback behind an authenticated HTTPS proxy or use an encrypted tunnel.
* **Supply Chain Hygiene**: Use verified releases from `ggml-org/llama.cpp` and trusted Hugging Face GGUF repositories. Automatic model downloads use a model name and quantization, so the downloaded file can change. Verify the cached GGUF against the trusted publisher's digest before sensitive use.

---

## Acknowledgments

* [ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp) (MIT License)
* [Qwen/Qwen2.5-7B-Instruct](https://huggingface.co/Qwen/Qwen2.5-7B-Instruct) (Apache 2.0 License)
* [bartowski/Qwen2.5-7B-Instruct-GGUF](https://huggingface.co/bartowski/Qwen2.5-7B-Instruct-GGUF) (imatrix GGUF quantizations)
