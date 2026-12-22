@echo off
rem Starts the game from this checkout on Windows (double-click it).
rem Saves, settings, logs and caches go to _local\win-appdata in this folder
rem instead of the user profile. Extra arguments are passed to the game.
rem The engine is looked for in _local\tools\godot-win; set GODOT to use another.
setlocal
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
