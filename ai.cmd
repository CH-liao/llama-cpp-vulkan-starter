@echo off
setlocal

:: Default configuration
set "MODEL=bartowski/Qwen2.5-7B-Instruct-GGUF:Q4_K_M"
set "HOST=127.0.0.1"
set "PORT=8080"
set "URL=http://%HOST%:%PORT%"
set "CHECK_ONLY=0"

:: Optional arguments:
::   .\ai --check                                      (verify setup without launching)
::   .\ai bartowski/Llama-3.2-3B-Instruct-GGUF:Q4_K_M  (launch with another GGUF model)
if /i "%~1"=="--check" set "CHECK_ONLY=1"
if "%CHECK_ONLY%"=="0" if not "%~1"=="" set "MODEL=%~1"

:: Locate llama-server.exe: 1) current script folder, 2) LLAMA_DIR env var, 3) C:\llama.cpp
set "SERVER_EXE="
if exist "%~dp0llama-server.exe" set "SERVER_EXE=%~dp0llama-server.exe"
if not defined SERVER_EXE if defined LLAMA_DIR if exist "%LLAMA_DIR%\llama-server.exe" set "SERVER_EXE=%LLAMA_DIR%\llama-server.exe"
if not defined SERVER_EXE if exist "C:\llama.cpp\llama-server.exe" set "SERVER_EXE=C:\llama.cpp\llama-server.exe"

if not defined SERVER_EXE goto :missing_server

echo ==================================================
echo   Local AI Launcher - llama.cpp + Vulkan GPU
echo   Server: %SERVER_EXE%
echo   Model : %MODEL%
echo   URL   : %URL%
echo   Browser will open automatically once ready.
echo   Press Ctrl + C to stop and release memory.
echo ==================================================
echo.

if "%CHECK_ONLY%"=="1" goto :check_ok

:: Poll /health in the background and open the default browser once HTTP 200 is returned
start "" powershell -NoProfile -WindowStyle Hidden -Command "$u = '%URL%'; $h = '%URL%/health'; for ($i = 0; $i -lt 180; $i++) { Start-Sleep -Seconds 1; if ($i -ge 5 -and -not (Get-Process -Name 'llama-server' -ErrorAction SilentlyContinue)) { break }; try { $r = Invoke-WebRequest -Uri $h -UseBasicParsing -TimeoutSec 2; if ($r.StatusCode -eq 200) { Start-Process $u; break } } catch {} }"

:: Run llama-server in the foreground so logs remain visible and Ctrl + C stops it cleanly
"%SERVER_EXE%" -hf "%MODEL%" -ngl 99 --host "%HOST%" --port "%PORT%"
endlocal
exit /b %ERRORLEVEL%

:check_ok
echo [OK] Launcher check passed. Ready to run.
endlocal
exit /b 0

:missing_server
echo [Error] Could not find llama-server.exe.
echo Download win-vulkan-x64.zip from https://github.com/ggml-org/llama.cpp/releases
echo and extract it to C:\llama.cpp, or set the LLAMA_DIR environment variable.
endlocal
exit /b 1
