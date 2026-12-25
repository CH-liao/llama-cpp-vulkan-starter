# llama.cpp Vulkan Starter（Windows + Intel Arc GPU 本地 LLM 部署專案）

這是一份針對 **Windows 無 NVIDIA 獨立顯卡筆電（Intel Arc 整合式顯示晶片 / AMD GPU）** 打造的本地大型語言模型（LLM）實戰部署套件。  
透過 [`llama.cpp`](https://github.com/ggml-org/llama.cpp) 的 **Vulkan GPU 加速後端**，無須安裝 Linux、WSL2 或 CUDA，即可完全離線在本機執行 4-bit 量化模型（以 `Qwen2.5-7B-Instruct` 為例），並同時提供內建網頁聊天室與 OpenAI 相容 API。

---

## 硬體實測環境與效能驗證

| 項目 | 實測規格 / 數據 |
| :--- | :--- |
| **處理器 (CPU)** | Intel Core Ultra 9 185H（16 核心 / 22 執行緒） |
| **系統記憶體 (RAM)** | 32 GB |
| **顯示卡 (GPU)** | Intel Arc Graphics（iGPU，透過 Vulkan 加速） |
| **推論引擎版本** | `llama.cpp` Windows Vulkan 預編譯版（`b13710-bin-win-vulkan-x64`） |
| **測試模型** | `bartowski/Qwen2.5-7B-Instruct-GGUF:Q4_K_M`（約 `4.68 GB`） |
| **實測共享 GPU 記憶體** | 約 `6547.1 MB`（約 `6.39 GB`，含權重與 KV Cache） |
| **實測推論負載 (`engtype_compute`)** | 穩定滿載 **`98.8% ～ 99.5%`**（已確認 100% 透過 GPU Compute 加速運算） |

---

## 專案結構

```text
llama-cpp-vulkan-starter/
├── .gitignore          # 排除大型 .gguf 模型權重、.exe/.dll 執行檔與虛擬環境
├── README.md           # 專案說明與完整實作指南
├── requirements.txt    # Python 相依套件清單（openai SDK）
├── start_server.ps1    # 一鍵偵測 Vulkan 裝置並啟動 llama-server 的 PowerShell 腳本
├── test_local_llm.py   # 透過 OpenAI 相容端點串流呼叫本機模型的 Python 範例
└── monitor_gpu.ps1     # 即時讀取 llama-server 記憶體與 GPU Compute 使用率的監控腳本
```

> **為什麼這個儲存庫不包含 `.gguf` 模型檔與 `llama-server.exe`？**  
> GitHub 單一檔案上限為 **100 MiB**（免費版 Git LFS 上限亦僅 **2 GB**），無法也不應存放動輒數 GB 的模型權重或預編譯二進位檔。本專案遵循業界標準做法：**程式碼與自動化腳本放 GitHub，模型由 `llama-server -hf` 自動從 Hugging Face 下載並快取於本機。**

---

## 快速上手（Windows）

### 1. 下載 `llama.cpp`（Vulkan 預編譯版）

1. 前往 [ggml-org/llama.cpp Releases](https://github.com/ggml-org/llama.cpp/releases)。
2. 在最新版本中下載名稱符合 **`llama-bXXXX-bin-win-vulkan-x64.zip`** 的檔案。
3. 解壓縮至 `C:\llama.cpp`（確認資料夾內直接包含 `llama-cli.exe` 與 `llama-server.exe`）。

### 2. 啟動本地模型伺服器

在專案資料夾開啟 PowerShell 並執行：

```powershell
.\start_server.ps1
```

* 首次啟動會自動從 Hugging Face 下載 `Qwen2.5-7B-Instruct-Q4_K_M.gguf`（約 `4.68 GB`）並快取在本機，之後啟動即可秒開。
* 看到伺服器監聽 `http://127.0.0.1:8080` 後，直接用瀏覽器打開 **http://127.0.0.1:8080** 即可使用內建網頁聊天室。
* 也可以透過參數切換不同模型或連接埠：
  ```powershell
  .\start_server.ps1 -Model "bartowski/Llama-3.2-3B-Instruct-GGUF:Q4_K_M" -Port 8080
  ```

### 3. 用 Python 串接本機 API

另開一個終端機視窗，安裝套件並執行測試程式：

```powershell
pip install -r requirements.txt
python .\test_local_llm.py "請用一句話解釋什麼是時間複雜度？"
```

### 4. 即時監測 GPU Compute 滿載狀態

當模型正在生成文字時，可於另一個 PowerShell 視窗執行監測腳本，直接查看 `llama-server` 的共享 GPU 記憶體與 `engtype_compute` 即時使用率：

```powershell
.\monitor_gpu.ps1 -Samples 5 -IntervalSec 1
```

*(提示：在 Windows 工作管理員 `Task Manager` → `Performance` → `GPU 0` 中，可將其中一張引擎圖表切換為 `Compute` 以即時觀察 60 秒負載曲線。)*

---

## 致謝與參考資源

* [ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp)（MIT License）
* [Qwen/Qwen2.5-7B-Instruct](https://huggingface.co/Qwen/Qwen2.5-7B-Instruct)（Apache 2.0 License）
* [bartowski/Qwen2.5-7B-Instruct-GGUF](https://huggingface.co/bartowski/Qwen2.5-7B-Instruct-GGUF)（imatrix GGUF 量化版）
