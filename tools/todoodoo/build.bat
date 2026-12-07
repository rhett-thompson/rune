@echo off
setlocal EnableExtensions DisableDelayedExpansion
for %%D in ("%~dp0..\..") do set "runeRoot=%%~fD"
if not exist "%runeRoot%\build" mkdir "%runeRoot%\build"
if not exist "%runeRoot%\build" exit /b 1
rem Use the static VC runtime library so the executable needs only Windows DLLs.
call "%runeRoot%\tools\odin.bat" build "%runeRoot%\tools\todoodoo" "-collection:rune=%runeRoot%\rune" -o:size -define:RAYLIB_SHARED=false -linker:msvc -subsystem:windows "-extra-linker-flags:/NODEFAULTLIB:vcruntime.lib libvcruntime.lib" "-out:%runeRoot%\build\todoodoo.exe"
if errorlevel 1 exit /b %errorlevel%

set "todoodooOdinRoot="
for /f "delims=" %%D in ('call "%runeRoot%\tools\odin.bat" root') do set "todoodooOdinRoot=%%D"
if not defined todoodooOdinRoot exit /b 1
set "todoodooNotices=%runeRoot%\build\todoodoo-notices"
if not exist "%todoodooNotices%" mkdir "%todoodooNotices%"
copy /y "%runeRoot%\LICENSE" "%todoodooNotices%\Rune.txt" >nul || exit /b 1
copy /y "%runeRoot%\third_party\clay\LICENSE.md" "%todoodooNotices%\Clay.txt" >nul || exit /b 1
copy /y "%runeRoot%\examples\assets\fonts\OFL.txt" "%todoodooNotices%\Inter-OFL.txt" >nul || exit /b 1
copy /y "%todoodooOdinRoot%\LICENSE" "%todoodooNotices%\Odin.txt" >nul || exit /b 1
copy /y "%todoodooOdinRoot%\vendor\raylib\LICENSE" "%todoodooNotices%\raylib.txt" >nul || exit /b 1
exit /b 0
