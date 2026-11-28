@echo off
setlocal
cd /d "%~dp0"

where docker >nul 2>nul
if errorlevel 1 (
  echo Docker Desktop with Docker Compose is required.
  pause
  exit /b 1
)

echo Starting CleanStream local services...
docker compose up -d
if errorlevel 1 (
  echo Docker Compose failed. Check Docker Desktop and the compose output above.
  pause
  exit /b 1
)

if not exist "%ProgramFiles%\obs-studio\bin\64bit\obs64.exe" (
  echo OBS Studio was not found in the default installation folder. Start OBS manually.
) else (
  tasklist /FI "IMAGENAME eq obs64.exe" | find /I "obs64.exe" >nul
  if errorlevel 1 start "" "%ProgramFiles%\obs-studio\bin\64bit\obs64.exe"
)

timeout /t 5 /nobreak >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\start-obs-outputs.ps1"
if errorlevel 1 (
  echo OBS outputs were not started automatically. Start Virtual Camera and Twitch streaming manually in OBS.
)

start "" "http://127.0.0.1:8080/publisher/"
start "" "http://127.0.0.1:8080/player/"
echo.
echo When the publisher page opens, choose OBS Virtual Camera and CABLE Output, then click Start clean uplink.
pause
