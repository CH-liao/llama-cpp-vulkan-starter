<#
.SYNOPSIS
    Launches a local llama.cpp Vulkan inference server (OpenAI-compatible API + built-in Web UI).
.DESCRIPTION
    Verifies that llama-server.exe exists in the target directory, lists available Vulkan devices,
    and starts llama-server with GPU offloading for a Hugging Face GGUF quantized model.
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

# 1. Verify that llama-server.exe exists
if (-not (Test-Path $serverExe)) {
    Write-Host "[Error] Could not find $serverExe" -ForegroundColor Red
    Write-Host "Please download the win-vulkan-x64.zip release from https://github.com/ggml-org/llama.cpp/releases" -ForegroundColor Yellow
    Write-Host "and extract it to $LlamaDir before running this script again." -ForegroundColor Yellow
    exit 1
}

# 2. List detected inference devices to confirm Vulkan GPU support
if (Test-Path $cliExe) {
    Write-Host "=== Detected Inference Devices ===" -ForegroundColor Cyan
    & $cliExe --list-devices
    Write-Host ""
}

# 3. Start llama-server (first run automatically downloads and caches the GGUF model from Hugging Face)
Write-Host "=== Starting llama-server (Vulkan GPU Acceleration) ===" -ForegroundColor Green
Write-Host "Model        : $Model"
Write-Host "GPU Layers   : $GpuLayers (-ngl)"
Write-Host "Web UI       : http://${HostAddr}:${Port}"
Write-Host "API Endpoint : http://${HostAddr}:${Port}/v1"
Write-Host "Press Ctrl + C to stop the server cleanly and release memory." -ForegroundColor DarkGray
Write-Host ""

& $serverExe -hf $Model -ngl $GpuLayers --host $HostAddr --port $Port
