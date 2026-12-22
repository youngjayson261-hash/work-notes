$ErrorActionPreference = 'Stop'
$account = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$scriptPath = Join-Path $PSScriptRoot 'reminder.ps1'
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 4)
$principal = New-ScheduledTaskPrincipal -UserId $account -LogonType Interactive -RunLevel Limited

# Each reminder can run even if the previous card is still open.
foreach ($at in '09:30', '16:30', '19:30', '20:30') {
    $name = 'WorkNotes-Progress-' + $at.Replace(':', '')
    $task = Get-ScheduledTask -TaskPath '\' -TaskName $name -ErrorAction SilentlyContinue
    if ($task) {
        # An older installation already has the 16:30 task. Its default time is unchanged.
        if ($task.Actions.Count -ne 1 -or -not $task.Actions[0].Arguments.Contains('"' + $scriptPath + '"')) {
            throw "任务 $name 已关联其他程序，请先核对任务计划程序中的路径。"
        }
    } else {
        $arguments = '-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File "' + $scriptPath + '" -Scheduled -At ' + $at
        $action = New-ScheduledTaskAction -Execute $ps -Argument $arguments -WorkingDirectory $PSScriptRoot
        $trigger = New-ScheduledTaskTrigger -Daily -At $at
        $description = if ($at -eq '09:30') { '安排今日事项' } else { '更新今日事项进展' }
        $task = Register-ScheduledTask -TaskName $name -Description "工作便签 · 每天 $at 提醒$description" -Action $action -Trigger $trigger -Settings $settings -Principal $principal
    }
    Get-ScheduledTaskInfo -TaskName $name | Select-Object TaskName,NextRunTime
}
