@echo off
title MALIX REMOTE - System Running
color 0A

echo ===================================================
echo               MALIX REMOTE SERVER
echo ===================================================
echo Starting Server in background...

:: Server ko naye window mein start karein
start "MALIX Server" cmd /k "cd /d D:\game zone\MALIX-REMOTE\apps\server && node .\src\index.js"

:: 3 second wait karein taake server start ho jaye
timeout /t 3 /nobreak > nul

echo Starting Windows Agent...
start "MALIX Agent" cmd /k "cd /d D:\game zone\MALIX-REMOTE\apps\windows-agent && set MALIX_DEVICE_TOKEN=2b8544268e45107672311978b1387d57af374885e43f546734805da515d9b1a0 && set MALIX_SERVER_URL=https://malix-remote-production.up.railway.app && dotnet run"

echo.
echo ===================================================
echo   SYSTEM IS RUNNING!
echo   Ab aap QR Code khol kar mobile se scan kar sakte hain.
echo ===================================================
echo.
echo Ye window band karne ke liye koi bhi key dabayein...
pause > nul