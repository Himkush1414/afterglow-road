@echo off
rem Starts the game like play.bat, in explore mode: no needs, no stamina, no
rem damage and no meters; every game, also a continued one, begins at the
rem place the content names. For development only.
rem Off again: start play.bat instead.
call "%~dp0play.bat" -- --explore
