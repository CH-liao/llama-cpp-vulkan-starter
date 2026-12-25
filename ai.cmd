@echo off
setlocal DisableDelayedExpansion

:: Default configuration
set "MODEL=bartowski/Qwen2.5-7B-Instruct-GGUF:Q4_K_M"
set "HOST=127.0.0.1"
set "PORT=8080"
set "URL=http://%HOST%:%PORT%"
set "CHECK_ONLY=0"

:: Safely capture the raw first argument into an environment variable before delayed expansion
set "RAW_ARG=%~1"

setlocal EnableDelayedExpansion

:: Reject any shell metacharacters or invalid characters in user input via PowerShell allowlist
if defined RAW_ARG (
    powershell -NoProfile -Command "$a = $env:RAW_ARG; if ($a -ieq '--check' -or $a -match '^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+(:[A-Za-z0-9._-]+)?$') { exit 0 } else { exit 1 }"
    if errorlevel 1 goto :invalid_arg
)

if /i "!RAW_ARG!"=="--check" set "CHECK_ONLY=1"
if "!CHECK_ONLY!"=="0" if defined RAW_ARG set "MODEL=!RAW_ARG!"

:: Locate llama-server.exe: 1) current script folder, 2) LLAMA_DIR env var, 3) C:\llama.cpp
set "SERVER_EXE="
if exist "%~dp0llama-server.exe" set "SERVER_EXE=%~dp0llama-server.exe"
if not defined SERVER_EXE if defined LLAMA_DIR if exist "!LLAMA_DIR!\llama-server.exe" set "SERVER_EXE=!LLAMA_DIR!\llama-server.exe"
if not defined SERVER_EXE if exist "C:\llama.cpp\llama-server.exe" set "SERVER_EXE=C:\llama.cpp\llama-server.exe"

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

:: Pre-check whether target port is already in use (works on all Windows 10/11 editions without admin)
powershell -NoProfile -Command "$p = [int]$env:PORT; $busy = [System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners() | Where-Object { $_.Port -eq $p }; if ($busy) { exit 1 } else { exit 0 }"
if errorlevel 1 goto :port_in_use

:: Poll /health in the background (bypassing system HTTP proxies, up to 30 min for first download)
start "" powershell -NoProfile -WindowStyle Hidden -Command "$u = $env:URL; $h = $u + '/health'; for ($i = 0; $i -lt 1800; $i++) { Start-Sleep -Seconds 1; if ($i -ge 5 -and -not (Get-Process -Name 'llama-server' -ErrorAction SilentlyContinue)) { break }; try { $req = [System.Net.HttpWebRequest]::Create($h); $req.Proxy = $null; $req.Timeout = 2000; $res = $req.GetResponse(); $code = [int]$res.StatusCode; $res.Close(); if ($code -eq 200) { Start-Process $u; break } } catch {} }"

:: Run llama-server in the foreground so logs remain visible and Ctrl + C stops it cleanly
"!SERVER_EXE!" -hf "!MODEL!" -ngl 99 --host "!HOST!" --port "!PORT!"
set "EXIT_CODE=!ERRORLEVEL!"
endlocal & endlocal & exit /b %EXIT_CODE%

:check_ok
echo [OK] Launcher check passed. Ready to run.
endlocal & endlocal & exit /b 0

:invalid_arg
echo [Error] Invalid model format or disallowed characters detected.
echo Expected format: owner/repo-name or owner/repo-name:quantization
echo Example: .\ai bartowski/Llama-3.2-3B-Instruct-GGUF:Q4_K_M
endlocal & endlocal & exit /b 1

:port_in_use
echo [Error] Port !PORT! is already in use by another process.
echo If llama-server is already running, open !URL! directly in your browser.
echo Otherwise, stop the conflicting process or use start_server.ps1 -Port 8081.
endlocal & endlocal & exit /b 1

:missing_server
echo [Error] Could not find llama-server.exe.
echo Download win-vulkan-x64.zip from https://github.com/ggml-org/llama.cpp/releases
echo and extract it to C:\llama.cpp, or set the LLAMA_DIR environment variable.
endlocal & endlocal & exit /b 1
