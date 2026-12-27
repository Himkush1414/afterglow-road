@echo off
rem Starts the game like play.bat, in explore mode: no needs, no stamina, no
rem damage and no meters; a new game begins at a lake. For development only.
rem Off again: start play.bat instead.
call "%~dp0play.bat" -- --explore
