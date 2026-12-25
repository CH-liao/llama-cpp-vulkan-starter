<#
.SYNOPSIS
    一鍵啟動本機 llama.cpp Vulkan 推論伺服器（OpenAI 相容 API + 內建網頁聊天介面）
.DESCRIPTION
    自動檢查 C:\llama.cpp\llama-server.exe 是否存在，並以 Vulkan GPU 加速模式
    載入指定的 Hugging Face GGUF 量化模型。
.EXAMPLE
    .\start_server.ps1
    .\start_server.ps1 -Model "bartowski/Qwen2.5-7B-Instruct-GGUF:Q4_K_M" -Port 8080
#>

param(
    [string]$LlamaDir = "C:\llama.cpp",
    [string]$Model = "bartowski/Qwen2.5-7B-Instruct-GGUF:Q4_K_M",
    [int]$GpuLayers = 99,
    [string]$HostAddr = "127.0.0.1",
    [int]$Port = 8080
)

$serverExe = Join-Path $LlamaDir "llama-server.exe"
$cliExe = Join-Path $LlamaDir "llama-cli.exe"

# 1. 檢查 llama-server.exe 是否存在
if (-not (Test-Path $serverExe)) {
    Write-Host "[錯誤] 找不到 $serverExe" -ForegroundColor Red
    Write-Host "請先前往 https://github.com/ggml-org/llama.cpp/releases 下載 win-vulkan-x64.zip，" -ForegroundColor Yellow
    Write-Host "並解壓縮至 $LlamaDir 後再重新執行此腳本。" -ForegroundColor Yellow
    exit 1
}

# 2. 列出目前 Vulkan 偵測到的 GPU 裝置（方便確認 Intel Arc / AMD / NVIDIA 是否就緒）
if (Test-Path $cliExe) {
    Write-Host "=== 偵測本機可用推論裝置 ===" -ForegroundColor Cyan
    & $cliExe --list-devices
    Write-Host ""
}

# 3. 啟動 llama-server（首次執行會自動從 Hugging Face 下載並快取 GGUF 模型）
Write-Host "=== 正在啟動 llama-server (Vulkan GPU 加速) ===" -ForegroundColor Green
Write-Host "模型      : $Model"
Write-Host "GPU 層數  : $GpuLayers (-ngl)"
Write-Host "網頁介面  : http://${HostAddr}:${Port}"
Write-Host "API 端點  : http://${HostAddr}:${Port}/v1"
Write-Host "按 Ctrl + C 可安全停止伺服器並釋放記憶體。" -ForegroundColor DarkGray
Write-Host ""

& $serverExe -hf $Model -ngl $GpuLayers --host $HostAddr --port $Port
