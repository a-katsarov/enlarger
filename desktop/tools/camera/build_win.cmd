@echo off
rem SPDX-License-Identifier: GPL-3.0-or-later
rem Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
rem
rem Builds Enlarger's camera helper for Windows (WPD) into build\enlarger-camera.exe. Run it in a "x64 Native
rem Tools Command Prompt" of Visual Studio (MSVC with the Windows SDK: PortableDeviceApi.h,
rem PortableDeviceGUIDs.lib). The Windows package takes it into resources\camera\ (README.md here).
setlocal
set HERE=%~dp0
if not exist "%HERE%build" mkdir "%HERE%build"
cl /nologo /EHsc /O2 /utf-8 /std:c++17 /DUNICODE /D_UNICODE "%HERE%enlarger-camera.cpp" /Fo"%HERE%build\\" /Fe"%HERE%build\enlarger-camera.exe" || exit /b 1
echo %HERE%build\enlarger-camera.exe
