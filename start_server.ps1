<#
.SYNOPSIS
    Launches a local llama.cpp Vulkan inference server (OpenAI-compatible API + built-in Web UI).
.DESCRIPTION
    Hardened launcher that enforces canonical IP/model validation, blocks UNC/SMB network paths
    before filesystem access (preventing NTLM hash leaks), resolves System32 via Win32 SpecialFolder
    APIs (resisting SystemRoot pollution), passes API keys via LLAMA_API_KEY instead of process
    command lines, refuses unauthenticated LAN bindings, and supports PID-bound browser auto-open.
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

function Test-SafeLocalDirectoryPath {
    param([string]$PathValue)
    # Reject UNC/SMB paths (\\server\share), forward-slash network paths, relative paths, ".." traversal,
    # and shell metacharacters (", &, |, <, >, %, ^, ;, control chars) BEFORE any Test-Path call
    if ([string]::IsNullOrWhiteSpace($PathValue)) { return $false }
    if ($PathValue -match '^(?:\\\\|//)') { return $false }
    if ($PathValue -match '\.\.') { return $false }
    if ($PathValue -match '[\x21\x22\x26\x7c\x3c\x3e\x25\x5e\x3b\x00-\x1f]') { return $false }
    if ($PathValue -notmatch '^[A-Za-z]:\\') { return $false }
    return $true
}

# 1. Strictly validate Model: alphanumeric segment starts, no ".." traversal, bounded length
if ($Model.Length -gt 200 -or $Model -match '\.\.' -or $Model -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*/[A-Za-z0-9][A-Za-z0-9._-]*(:[A-Za-z0-9][A-Za-z0-9._-]*)?$') {
    Write-Host "[Error] Invalid -Model value. Expected owner/repo or owner/repo:quant (no '..' or leading punctuation)." -ForegroundColor Red
    exit 1
}

# 2. Strictly validate HostAddr: accept only 'localhost', canonical dotted-quad IPv4, or scopeless IPv6
# Rejects decimal-integer IPs ('0', '2130706433'), shorthand IPv4 ('127.1'), and IPv6 scope IDs ('fe80::1%1')
$parsedIp = $null
$isLocalhostName = ($HostAddr.ToLowerInvariant() -eq "localhost")
$isValidCanonicalIp = $false

if (-not $isLocalhostName) {
    if ($HostAddr -match '%' -or -not [System.Net.IPAddress]::TryParse($HostAddr, [ref]$parsedIp)) {
        Write-Host "[Error] Invalid -HostAddr value. Must be 'localhost', canonical IPv4 (e.g. 127.0.0.1), or scopeless IPv6 (e.g. ::1)." -ForegroundColor Red
        exit 1
    }
    if ($parsedIp.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) {
        if ($HostAddr -notmatch '^\d{1,3}(\.\d{1,3}){3}$' -or $parsedIp.ToString() -ne $HostAddr) {
            Write-Host "[Error] Non-canonical IPv4 -HostAddr rejected. Use standard dotted-quad notation (e.g. 127.0.0.1)." -ForegroundColor Red
            exit 1
        }
        $isValidCanonicalIp = $true
    } elseif ($parsedIp.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6) {
        if ($parsedIp.ScopeId -ne 0) {
            Write-Host "[Error] IPv6 scope IDs are not permitted in -HostAddr." -ForegroundColor Red
            exit 1
        }
        $isValidCanonicalIp = $true
    } else {
        Write-Host "[Error] Unsupported address family in -HostAddr." -ForegroundColor Red
        exit 1
    }
}

# 3. Resolve llama-server.exe path (local drive only, Leaf file only, CWD binary-planting resistant priority)
$resolvedDir = $null
if (-not [string]::IsNullOrWhiteSpace($LlamaDir)) {
    if (-not (Test-SafeLocalDirectoryPath -PathValue $LlamaDir)) {
        Write-Host "[Error] Invalid -LlamaDir. Must be a local drive path (e.g. C:\llama.cpp); UNC/network and relative paths are blocked." -ForegroundColor Red
        exit 1
    }
    if (Test-Path -LiteralPath (Join-Path $LlamaDir "llama-server.exe") -PathType Leaf) {
        $resolvedDir = $LlamaDir
    } else {
        Write-Host "[Error] Could not find llama-server.exe file in the specified -LlamaDir." -ForegroundColor Red
        exit 1
    }
} elseif (-not [string]::IsNullOrWhiteSpace($env:LLAMA_DIR)) {
    if (-not (Test-SafeLocalDirectoryPath -PathValue $env:LLAMA_DIR)) {
        Write-Host "[Error] Invalid LLAMA_DIR environment variable. Must be a local drive path; UNC/network and relative paths are blocked." -ForegroundColor Red
        exit 1
    }
    if (Test-Path -LiteralPath (Join-Path $env:LLAMA_DIR "llama-server.exe") -PathType Leaf) {
        $resolvedDir = $env:LLAMA_DIR
    } else {
        Write-Host "[Error] Could not find llama-server.exe file in LLAMA_DIR." -ForegroundColor Red
        exit 1
    }
} else {
    # Prefer trusted standard install location C:\llama.cpp before falling back to script directory
    $candidates = @("C:\llama.cpp")
    if ($PSScriptRoot -and (Test-SafeLocalDirectoryPath -PathValue $PSScriptRoot)) {
        $candidates += $PSScriptRoot
    }

    foreach ($dir in $candidates) {
        if (Test-Path -LiteralPath (Join-Path $dir "llama-server.exe") -PathType Leaf) {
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
$isLoopback = $isLocalhostName -or ($isValidCanonicalIp -and [System.Net.IPAddress]::IsLoopback($parsedIp))
if (-not $isLoopback) {
    if (-not $hasApiKey -and -not $CheckOnly -and $Host.Name -eq 'ConsoleHost' -and
        -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected) {
        $secret = $null
        try {
            $secret = Read-Host "Private API key for $HostAddr (hidden, Enter to cancel)" -AsSecureString -ErrorAction Stop
            if (-not $secret -or -not $secret.Length) { exit 1 }
            $effectiveApiKey = [System.Net.NetworkCredential]::new('', $secret).Password
            $hasApiKey = -not [string]::IsNullOrWhiteSpace($effectiveApiKey)
        } catch {
            Write-Host "[Security Error] Hidden input unavailable. Set LLAMA_API_KEY before launching." -ForegroundColor Red
            exit 1
        } finally {
            if ($null -ne $secret) { $secret.Dispose() }
        }
    }
    if (-not $hasApiKey -or $effectiveApiKey -match '(^|,)\s*(local-no-key-needed|my-secret-token)?\s*(,|$)') {
        Write-Host "[Security Error] Non-loopback binding requires a private API key. Set LLAMA_API_KEY or use -HostAddr 127.0.0.1." -ForegroundColor Red
        exit 1
    }
    Write-Warning "This launcher uses HTTP. Use a trusted encrypted tunnel or a TLS proxy to protect prompts and keys."
}

# 5. Check if the target TCP port is already occupied
$portInUse = [System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners() |
    Where-Object { $_.Port -eq $Port }
if ($portInUse) {
    Write-Host "[Error] TCP port $Port is already in use by another process." -ForegroundColor Red
    Write-Host "Stop the existing process or pass a different port, e.g. -Port 8081." -ForegroundColor Yellow
    exit 1
}

# Format URL canonically for both IPv4 and IPv6 (wrap IPv6 addresses in brackets per RFC 3986)
$normalizedHost = if ($isValidCanonicalIp) { $parsedIp.ToString() } else { "localhost" }
$browserHost = $normalizedHost
if ($isValidCanonicalIp -and ($parsedIp.Equals([System.Net.IPAddress]::Any) -or $parsedIp.Equals([System.Net.IPAddress]::IPv6Any))) {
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

# Pure static pre-flight exit: execute ZERO external binaries in -CheckOnly mode
if ($CheckOnly) {
    Write-Host "[OK] Pre-flight check passed. Ready to start." -ForegroundColor Green
    exit 0
}

# 6. List detected inference devices to confirm Vulkan GPU support
if (Test-Path -LiteralPath $cliExe -PathType Leaf) {
    Write-Host "=== Detected Inference Devices ===" -ForegroundColor Cyan
    & $cliExe --list-devices
    Write-Host ""
}

# 7. Optionally launch a PID-bound background poller via Win32 SpecialFolder System32 PowerShell
# Immune to $env:SystemRoot pollution, CWD binary hijacking, script interpolation, redirects, and zombie loops
if ($OpenBrowser) {
    $system32Dir = [Environment]::GetFolderPath([Environment+SpecialFolder]::System)
    $psExe = Join-Path $system32Dir "WindowsPowerShell\v1.0\powershell.exe"
    $prevPollUrl = $env:LLAMA_POLL_URL
    $prevParentPid = $env:LLAMA_PARENT_PID
    $prevInheritedKey = $env:LLAMA_API_KEY
    $env:LLAMA_POLL_URL = $webUrl
    $env:LLAMA_PARENT_PID = $PID.ToString()
    # Scrub inherited LLAMA_API_KEY before spawning background poller (least-privilege secret isolation, CWE-526)
    Remove-Item Env:LLAMA_API_KEY -ErrorAction SilentlyContinue
    $pollScript = @'
$u = $env:LLAMA_POLL_URL
$parentPid = [int]$env:LLAMA_PARENT_PID
$h = $u + '/health'
for ($i = 0; $i -lt 1800; $i++) {
    Start-Sleep -Seconds 1
    if (-not (Get-Process -Id $parentPid -ErrorAction SilentlyContinue)) { break }
    try {
        $req = [System.Net.HttpWebRequest]::Create($h)
        $req.Proxy = $null
        $req.AllowAutoRedirect = $false
        $req.Timeout = 2000
        $res = $req.GetResponse()
        $code = [int]$res.StatusCode
        $sr = New-Object System.IO.StreamReader($res.GetResponseStream())
        $body = $sr.ReadToEnd()
        $sr.Close()
        $res.Close()
        if ($code -eq 200 -and $body -match '"status"\s*:\s*"ok"') {
            Start-Process $u
            break
        }
    } catch {}
}
'@
    try {
        Start-Process -FilePath $psExe -WindowStyle Hidden -ArgumentList @("-NoProfile", "-Command", $pollScript)
    } finally {
        if ($null -eq $prevPollUrl) { Remove-Item Env:LLAMA_POLL_URL -ErrorAction SilentlyContinue } else { $env:LLAMA_POLL_URL = $prevPollUrl }
        if ($null -eq $prevParentPid) { Remove-Item Env:LLAMA_PARENT_PID -ErrorAction SilentlyContinue } else { $env:LLAMA_PARENT_PID = $prevParentPid }
        if ($null -eq $prevInheritedKey) { Remove-Item Env:LLAMA_API_KEY -ErrorAction SilentlyContinue } else { $env:LLAMA_API_KEY = $prevInheritedKey }
    }
}

# 8. Pass API key via LLAMA_API_KEY env var (avoids exposing secret in process command line) and run llama-server
$serverArgs = @(
    "-hf", $Model,
    "-ngl", $GpuLayers.ToString(),
    "--host", $normalizedHost,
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
