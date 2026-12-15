Option Explicit
Dim fso, shell, baseDir, localGui, installedGui, targetGui, psExe, b64, psCmd

Set fso = CreateObject("Scripting.FileSystemObject")
Set shell = CreateObject("WScript.Shell")

baseDir = fso.GetParentFolderName(WScript.ScriptFullName)
psExe = shell.ExpandEnvironmentStrings("%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe")

If InStr(1, LCase(baseDir), ".zip\", 1) > 0 Then
    b64 = "0JLRiyDQt9Cw0L/Rg9GB0YLQuNC70LggQ2hyb3h5INC/0YDRj9C80L4g0LjQtyDQsNGA0YXQuNCy0LAgWklQLg0KDQrQodC90LDRh9Cw0LvQsCDRgNCw0YHQv9Cw0LrRg9C50YLQtSDQstGB0Y4g0L/QsNC/0LrRgyDRhtC10LvQuNC60L7QvCAo0L/RgNCw0LLRi9C5INC60LvQuNC6INC/0L4gQ2hyb3h5LVdpbmRvd3MuemlwIC0+IMKr0JjQt9Cy0LvQtdGH0Ywg0LLRgdGRLi4uwrspLCDQsCDQt9Cw0YLQtdC8INC+0YLQutGA0L7QudGC0LUgQ2hyb3h5INGB0L3QvtCy0LAu"
    psCmd = """" & psExe & """ -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command ""Add-Type -AssemblyName System.Windows.Forms; $m=[System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('" & b64 & "')); [void][System.Windows.Forms.MessageBox]::Show($m,'Chroxy',[System.Windows.Forms.MessageBoxButtons]::OK,[System.Windows.Forms.MessageBoxIcon]::Warning)"""
    shell.Run psCmd, 0, False
    WScript.Quit 1
End If

localGui = fso.BuildPath(baseDir, "scripts\gui.ps1")
installedGui = "C:\ProgramData\Chroxy\scripts\gui.ps1"

If fso.FileExists(localGui) Then
    targetGui = localGui
ElseIf fso.FileExists(installedGui) Then
    targetGui = installedGui
Else
    b64 = "0JLRiyDQt9Cw0L/Rg9GB0YLQuNC70LggQ2hyb3h5INC/0YDRj9C80L4g0LjQtyDQsNGA0YXQuNCy0LAgWklQLg0KDQrQodC90LDRh9Cw0LvQsCDRgNCw0YHQv9Cw0LrRg9C50YLQtSDQstGB0Y4g0L/QsNC/0LrRgyDRhtC10LvQuNC60L7QvCAo0L/RgNCw0LLRi9C5INC60LvQuNC6INC/0L4gQ2hyb3h5LVdpbmRvd3MuemlwIC0+IMKr0JjQt9Cy0LvQtdGH0Ywg0LLRgdGRLi4uwrspLCDQsCDQt9Cw0YLQtdC8INC+0YLQutGA0L7QudGC0LUgQ2hyb3h5INGB0L3QvtCy0LAu"
    psCmd = """" & psExe & """ -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command ""Add-Type -AssemblyName System.Windows.Forms; $m=[System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('" & b64 & "')); [void][System.Windows.Forms.MessageBox]::Show($m,'Chroxy',[System.Windows.Forms.MessageBoxButtons]::OK,[System.Windows.Forms.MessageBoxIcon]::Warning)"""
    shell.Run psCmd, 0, False
    WScript.Quit 1
End If

psCmd = """" & psExe & """ -STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & targetGui & """"
shell.Run psCmd, 0, False
WScript.Quit 0
