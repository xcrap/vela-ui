@echo off
cd /d "%~dp0"
python -m PyInstaller --noconfirm --clean --windowed --onedir --name VelaApp --add-binary "model.exe;." --add-data "controls.js;." --add-data "shaders;shaders" --hidden-import PySide6.QtSvg run_windows.py
