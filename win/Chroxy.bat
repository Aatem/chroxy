@echo off
chcp 65001 >nul
echo "%~dp0" | findstr /I /C:".zip\" >nul
if %errorlevel%==0 goto :zip_warn
set "PS_SCRIPT=%~dp0scripts\gui.ps1"
if not exist "%PS_SCRIPT%" set "PS_SCRIPT=C:\ProgramData\Chroxy\scripts\gui.ps1"
if not exist "%PS_SCRIPT%" goto :zip_warn
start "" powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%PS_SCRIPT%"
exit /b 0

:zip_warn
powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "Add-Type -AssemblyName System.Windows.Forms; $m=[System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('0JLRiyDQt9Cw0L/Rg9GB0YLQuNC70LggQ2hyb3h5INC/0YDRj9C80L4g0LjQtyDQsNGA0YXQuNCy0LAgWklQLg0KDQrQodC90LDRh9Cw0LvQsCDRgNCw0YHQv9Cw0LrRg9C50YLQtSDQstGB0Y4g0L/QsNC/0LrRgyDRhtC10LvQuNC60L7QvCAo0L/RgNCw0LLRi9C5INC60LvQuNC6INC/0L4gQ2hyb3h5LVdpbmRvd3MuemlwIC0+IMKr0JjQt9Cy0LvQtdGH0Ywg0LLRgdGRLi4uwrspLCDQsCDQt9Cw0YLQtdC8INC+0YLQutGA0L7QudGC0LUgQ2hyb3h5INGB0L3QvtCy0LAu')); [void][System.Windows.Forms.MessageBox]::Show($m,'Chroxy',[System.Windows.Forms.MessageBoxButtons]::OK,[System.Windows.Forms.MessageBoxIcon]::Warning)"
echo Не найден файл "%PS_SCRIPT%". Сначала распакуйте архив целиком в отдельную папку.
pause
exit /b 1
