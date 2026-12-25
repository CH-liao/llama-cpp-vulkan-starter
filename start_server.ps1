<#
.SYNOPSIS
    Launches a local llama.cpp Vulkan inference server (OpenAI-compatible API + built-in Web UI).
.DESCRIPTION
    Auto-detects llama-server.exe, validates host/model/port inputs strictly (blocking path traversal,
    leading-dash argument injection, and CWD binary hijacking), checks port availability, passes API keys
    via LLAMA_API_KEY instead of process command lines, warns on unauthenticated non-loopback bindings,
    and optionally opens the Web UI automatically once the model is ready.
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\start_server.ps1
    powershell -ExecutionPolicy Bypass -File .\start_server.ps1 -OpenBrowser
    powershell -ExecutionPolicy Bypass -File .\start_server.ps1 -Model "bartowski/Llama-3.2-3B-Instruct-GGUF:Q4_K_M" -Port 8081
#>

param(
    [string]$LlamaDir = "",

    [ValidateNotNullOrEmpty()]
    [string]$Model = "bartowski/Qwen2.5-7B-Instruct-GGUF:Q4_K_M",

    [ValidateRange(0, 999)]
    [int]$GpuLayers = 99,

    [ValidateNotNullOrEmpty()]
    [string]$HostAddr = "127.0.0.1",

    [ValidateRange(1, 65535)]
    [int]$Port = 8080,

    [string]$ApiKey = "",

    [switch]$OpenBrowser,

    [switch]$CheckOnly
)

# 1. Strictly validate Model: alphanumeric segment starts, no ".." traversal, bounded length
if ($Model.Length -gt 200 -or $Model -match '\.\.' -or $Model -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*/[A-Za-z0-9][A-Za-z0-9._-]*(:[A-Za-z0-9][A-Za-z0-9._-]*)?$') {
    Write-Host "[Error] Invalid -Model value. Expected owner/repo or owner/repo:quant (no '..' or leading punctuation)." -ForegroundColor Red
    exit 1
}

# 2. Strictly validate HostAddr: allow only 'localhost' or a valid IPv4/IPv6 address
$parsedIp = $null
$isLocalhostName = ($HostAddr.ToLowerInvariant() -eq "localhost")
$isValidIp = [System.Net.IPAddress]::TryParse($HostAddr, [ref]$parsedIp)
if (-not $isLocalhostName -and -not $isValidIp) {
    Write-Host "[Error] Invalid -HostAddr value. Must be 'localhost' or a valid IPv4/IPv6 address." -ForegroundColor Red
    exit 1
}

# 3. Resolve llama-server.exe path (verify Leaf file, never a directory)
# If -LlamaDir is explicitly provided, do NOT silently fall back to another directory
$resolvedDir = $null
if (-not [string]::IsNullOrWhiteSpace($LlamaDir)) {
    if (Test-Path -LiteralPath (Join-Path $LlamaDir "llama-server.exe") -PathType Leaf) {
        $resolvedDir = $LlamaDir
    } else {
        Write-Host "[Error] Could not find llama-server.exe file in the specified -LlamaDir." -ForegroundColor Red
        exit 1
    }
} else {
    $candidates = @()
    if ($PSScriptRoot) { $candidates += $PSScriptRoot }
    if ($env:LLAMA_DIR) { $candidates += $env:LLAMA_DIR }
    $candidates += "C:\llama.cpp"

    foreach ($dir in $candidates) {
        if ($dir -and (Test-Path -LiteralPath (Join-Path $dir "llama-server.exe") -PathType Leaf)) {
            $resolvedDir = $dir
            break
        }
    }

    if (-not $resolvedDir) {
        Write-Host "[Error] Could not find llama-server.exe in any candidate directory." -ForegroundColor Red
        Write-Host "Checked: $($candidates -join ', ')" -ForegroundColor DarkGray
        Write-Host "Download win-vulkan-x64.zip from https://github.com/ggml-org/llama.cpp/releases" -ForegroundColor Yellow
        Write-Host "and extract it to C:\llama.cpp (or pass -LlamaDir <path>)." -ForegroundColor Yellow
        exit 1
    }
}

$serverExe = Join-Path $resolvedDir "llama-server.exe"
$cliExe = Join-Path $resolvedDir "llama-cli.exe"

# 4. Security check: consider both -ApiKey and inherited $env:LLAMA_API_KEY consistently
$effectiveApiKey = if (-not [string]::IsNullOrWhiteSpace($ApiKey)) { $ApiKey } else { $env:LLAMA_API_KEY }
$hasApiKey = -not [string]::IsNullOrWhiteSpace($effectiveApiKey)
$isLoopback = $isLocalhostName -or ($isValidIp -and [System.Net.IPAddress]::IsLoopback($parsedIp))
if ((-not $isLoopback) -and (-not $hasApiKey)) {
    Write-Host "==================================================================" -ForegroundColor Red
    Write-Host "[SECURITY WARNING] Binding to '$HostAddr' without an API key!" -ForegroundColor Red
    Write-Host "Anyone on your local network can access your API and GPU without" -ForegroundColor Yellow
    Write-Host "authentication. Use -HostAddr 127.0.0.1 or set -ApiKey / LLAMA_API_KEY." -ForegroundColor Yellow
    Write-Host "==================================================================" -ForegroundColor Red
    Write-Host ""
}

# 5. Check if the target TCP port is already occupied
$portInUse = [System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners() |
    Where-Object { $_.Port -eq $Port }
if ($portInUse) {
    Write-Host "[Error] TCP port $Port is already in use by another process." -ForegroundColor Red
    Write-Host "Stop the existing process or pass a different port, e.g. -Port 8081." -ForegroundColor Yellow
    exit 1
}

# 6. List detected inference devices to confirm Vulkan GPU support
if (Test-Path -LiteralPath $cliExe -PathType Leaf) {
    Write-Host "=== Detected Inference Devices ===" -ForegroundColor Cyan
    & $cliExe --list-devices
    Write-Host ""
}

# Format URL properly for both IPv4 and IPv6 (wrap IPv6 addresses in brackets per RFC 3986)
$browserHost = $HostAddr
if ($isValidIp -and ($parsedIp.Equals([System.Net.IPAddress]::Any) -or $parsedIp.Equals([System.Net.IPAddress]::IPv6Any))) {
    $browserHost = "127.0.0.1"
} elseif ($browserHost -match ":") {
    $browserHost = "[$browserHost]"
}
$webUrl = "http://${browserHost}:${Port}"

Write-Host "=== Starting llama-server (Vulkan GPU Acceleration) ===" -ForegroundColor Green
Write-Host "Server       : $serverExe"
Write-Host "Model        : $Model"
Write-Host "GPU Layers   : $GpuLayers (-ngl)"
Write-Host "Web UI       : $webUrl"
Write-Host "API Endpoint : $webUrl/v1"
if ($hasApiKey) {
    Write-Host "API Auth     : Enabled (passed via LLAMA_API_KEY env var)" -ForegroundColor Cyan
}
Write-Host "Press Ctrl + C to stop the server cleanly and release memory." -ForegroundColor DarkGray
Write-Host ""

if ($CheckOnly) {
    Write-Host "[OK] Pre-flight check passed. Ready to start." -ForegroundColor Green
    exit 0
}

# 7. Optionally launch a background poller via absolute System32 PowerShell (no CWD hijack, no script interpolation, no redirects)
if ($OpenBrowser) {
    $psExe = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
    $prevPollUrl = $env:LLAMA_POLL_URL
    $env:LLAMA_POLL_URL = $webUrl
    $pollScript = @'
$u = $env:LLAMA_POLL_URL
$h = $u + '/health'
for ($i = 0; $i -lt 1800; $i++) {
    Start-Sleep -Seconds 1
    if ($i -ge 5 -and -not (Get-Process -Name 'llama-server' -ErrorAction SilentlyContinue)) { break }
    try {
        $req = [System.Net.HttpWebRequest]::Create($h)
        $req.Proxy = $null
        $req.AllowAutoRedirect = $false
        $req.Timeout = 2000
        $res = $req.GetResponse()
        $code = [int]$res.StatusCode
        $res.Close()
        if ($code -eq 200) {
            Start-Process $u
            break
        }
    } catch {}
}
'@
    try {
        Start-Process -FilePath $psExe -WindowStyle Hidden -ArgumentList @("-NoProfile", "-Command", $pollScript)
    } finally {
        if ($null -eq $prevPollUrl) {
            Remove-Item Env:LLAMA_POLL_URL -ErrorAction SilentlyContinue
        } else {
            $env:LLAMA_POLL_URL = $prevPollUrl
        }
    }
}

# 8. Pass API key via LLAMA_API_KEY env var (avoids exposing secret in process command line) and run llama-server
$serverArgs = @(
    "-hf", $Model,
    "-ngl", $GpuLayers.ToString(),
    "--host", $HostAddr,
    "--port", $Port.ToString()
)

$prevApiKey = $env:LLAMA_API_KEY
try {
    if ($hasApiKey) {
        $env:LLAMA_API_KEY = $effectiveApiKey
    }
    & $serverExe @serverArgs
    $exitCode = $LASTEXITCODE
} finally {
    if ($null -eq $prevApiKey) {
        Remove-Item Env:LLAMA_API_KEY -ErrorAction SilentlyContinue
    } else {
        $env:LLAMA_API_KEY = $prevApiKey
    }
}

exit $exitCode
