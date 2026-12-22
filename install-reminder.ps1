$ErrorActionPreference = 'Stop'
$name = 'WorkNotes-Progress-1630'
$account = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$scriptPath = Join-Path $PSScriptRoot 'reminder.ps1'
$arguments = '-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File "' + $scriptPath + '" -Scheduled'
$action = New-ScheduledTaskAction -Execute $ps -Argument $arguments -WorkingDirectory $PSScriptRoot
$trigger = New-ScheduledTaskTrigger -Daily -At '16:30'
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 7)
$principal = New-ScheduledTaskPrincipal -UserId $account -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName $name -Description '工作便签 · 每天下午四点半提醒更新今日事项进展' -Action $action -Trigger $trigger -Settings $settings -Principal $principal | Select-Object TaskName,State
Get-ScheduledTaskInfo -TaskName $name | Select-Object TaskName,NextRunTime | Format-List
