@echo off
setlocal DisableDelayedExpansion

:: Capture script directory before enabling delayed expansion so paths containing "!" stay intact
set "SCRIPT_DIR=%~dp0"
set "PS_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"

setlocal EnableExtensions EnableDelayedExpansion

if not exist "!PS_EXE!" goto :missing_powershell

:: Defaults (override safely via environment variables: LLAMA_MODEL, LLAMA_PORT, LLAMA_DIR, LLAMA_CHECK_ONLY)
:: Note: This launcher intentionally ignores positional %1/%* CLI args to completely eliminate cmd.exe quote-escape injection.
:: For full CLI flag customization, use: powershell -ExecutionPolicy Bypass -File .\start_server.ps1
set "HOST=127.0.0.1"
set "MODEL=bartowski/Qwen2.5-7B-Instruct-GGUF:Q4_K_M"
set "PORT=8080"
set "CHECK_ONLY=0"

if defined LLAMA_MODEL set "MODEL=!LLAMA_MODEL!"
if defined LLAMA_PORT set "PORT=!LLAMA_PORT!"
if "!LLAMA_CHECK_ONLY!"=="1" set "CHECK_ONLY=1"

:: Validate MODEL and PORT against strict allowlists using absolute System32 PowerShell (prevents CWD binary hijacking, .. traversal, and -arg injection)
"!PS_EXE!" -NoProfile -Command "$m = $env:MODEL; $p = $env:PORT; if ($m.Length -gt 200 -or $m -match '\.\.' -or $m -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*/[A-Za-z0-9][A-Za-z0-9._-]*(:[A-Za-z0-9][A-Za-z0-9._-]*)?$') { Write-Host '[Error] Invalid LLAMA_MODEL format. Expected owner/repo or owner/repo:quant (no .. or leading punctuation).' -ForegroundColor Red; exit 1 }; if ($p -notmatch '^[0-9]+$' -or [int]$p -lt 1 -or [int]$p -gt 65535) { Write-Host '[Error] Invalid LLAMA_PORT. Expected an integer between 1 and 65535.' -ForegroundColor Red; exit 1 }"
if errorlevel 1 goto :fail_exit

set "URL=http://!HOST!:!PORT!"

:: Locate llama-server.exe (verify file, not directory): 1) script directory, 2) LLAMA_DIR env var, 3) C:\llama.cpp
set "SERVER_EXE="
if exist "!SCRIPT_DIR!llama-server.exe" if not exist "!SCRIPT_DIR!llama-server.exe\" set "SERVER_EXE=!SCRIPT_DIR!llama-server.exe"
if not defined SERVER_EXE if defined LLAMA_DIR if exist "!LLAMA_DIR!\llama-server.exe" if not exist "!LLAMA_DIR!\llama-server.exe\" set "SERVER_EXE=!LLAMA_DIR!\llama-server.exe"
if not defined SERVER_EXE if exist "C:\llama.cpp\llama-server.exe" if not exist "C:\llama.cpp\llama-server.exe\" set "SERVER_EXE=C:\llama.cpp\llama-server.exe"

if not defined SERVER_EXE goto :missing_server

echo ==================================================
echo   Local AI Launcher - llama.cpp + Vulkan GPU
echo   Server: !SERVER_EXE!
echo   Model : !MODEL!
echo   URL   : !URL!
echo   Browser will open automatically once ready.
echo   Press Ctrl + C to stop and release memory.
echo ==================================================
echo.

if "!CHECK_ONLY!"=="1" goto :check_ok

:: Pre-check whether target TCP port is already in use (works on all Windows 10/11 editions without admin)
"!PS_EXE!" -NoProfile -Command "$p = [int]$env:PORT; $busy = [System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners() | Where-Object { $_.Port -eq $p }; if ($busy) { exit 1 } else { exit 0 }"
if errorlevel 1 goto :port_in_use

:: Poll /health in the background (absolute PowerShell path, proxy bypass, no redirects, up to 30 min wait)
start "" "!PS_EXE!" -NoProfile -WindowStyle Hidden -Command "$u = $env:URL; $h = $u + '/health'; for ($i = 0; $i -lt 1800; $i++) { Start-Sleep -Seconds 1; if ($i -ge 5 -and -not (Get-Process -Name 'llama-server' -ErrorAction SilentlyContinue)) { break }; try { $req = [System.Net.HttpWebRequest]::Create($h); $req.Proxy = $null; $req.AllowAutoRedirect = $false; $req.Timeout = 2000; $res = $req.GetResponse(); $code = [int]$res.StatusCode; $res.Close(); if ($code -eq 200) { Start-Process $u; break } } catch {} }"

:: Run llama-server in the foreground so logs remain visible and Ctrl + C stops it cleanly
"!SERVER_EXE!" -hf "!MODEL!" -ngl 99 --host "!HOST!" --port "!PORT!"
set "EXIT_CODE=!ERRORLEVEL!"
endlocal & endlocal & exit /b %EXIT_CODE%

:check_ok
echo [OK] Launcher check passed. Ready to run.
endlocal & endlocal & exit /b 0

:port_in_use
echo [Error] Port !PORT! is already in use by another process.
echo If llama-server is already running, open !URL! directly in your browser.
echo Otherwise, stop the conflicting process or set LLAMA_PORT=8081 before running .\ai.
endlocal & endlocal & exit /b 1

:missing_server
echo [Error] Could not find llama-server.exe.
echo Download win-vulkan-x64.zip from https://github.com/ggml-org/llama.cpp/releases
echo and extract it to C:\llama.cpp, or set the LLAMA_DIR environment variable.
endlocal & endlocal & exit /b 1

:missing_powershell
echo [Error] Could not find Windows PowerShell at !PS_EXE!.
endlocal & endlocal & exit /b 1

:fail_exit
endlocal & endlocal & exit /b 1
