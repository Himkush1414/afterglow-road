@echo off
rem Starts the game from this checkout on Windows (double-click it).
rem Saves, settings, logs and caches go to _local\win-appdata in this folder
rem instead of the user profile. Extra arguments are passed to the game.
rem The engine is looked for in _local\tools\godot-win; set GODOT to use another.
rem Windows ends a game that asks for memory when none is left, so with less
rem than NEED_MB free (memory and page file) it asks before it starts.
setlocal
set "NEED_MB=6000"
set "FREE_MB=0"
for /f %%M in ('powershell -NoProfile -Command "[int]((Get-CimInstance Win32_OperatingSystem).FreeVirtualMemory / 1024)" 2^>nul') do set "FREE_MB=%%M"
if %FREE_MB% GTR 0 echo Free memory: %FREE_MB% MB, the game needs about 5000 MB.
if %FREE_MB% GTR 0 if %FREE_MB% LSS %NEED_MB% (
	echo.
	echo Too little memory is free: the game may end while it loads.
	echo Close other programs ^(browsers, editors, WSL^), then press a key to start,
	echo or close this window.
	pause
)
for %%I in ("%~dp0..") do set "ROOT=%%~fI"
set "APPDATA=%ROOT%\_local\win-appdata"
set "LOCALAPPDATA=%APPDATA%"
if not exist "%APPDATA%" mkdir "%APPDATA%"
if not exist "%APPDATA%" (
	echo Cannot create %APPDATA%
	pause
	exit /b 1
)
if not defined GODOT for /r "%ROOT%\_local\tools\godot-win" %%F in (Godot_v*_win64_console.exe) do set "GODOT=%%F"
if not defined GODOT (
	echo No Godot found in %ROOT%\_local\tools\godot-win
	pause
	exit /b 1
)
echo Saves and logs: %APPDATA%\Godot\app_userdata
echo Importing changed assets...
"%GODOT%" --headless --path "%ROOT%\game" --import >nul 2>&1
"%GODOT%" --path "%ROOT%\game" %*
