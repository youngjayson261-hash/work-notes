# Run with Windows PowerShell 5.1 -NoProfile -STA. Test only disposable data.
$ErrorActionPreference = 'Stop'
$source = Split-Path -Parent $PSScriptRoot
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('work-notes-test-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($testRoot)
$checked = 0
function Assert-Notes($condition, $label) {
    if (-not $condition) { throw "FAIL: $label" }
    $script:checked++
    Write-Output "ok $label"
}
function Invoke-NoteButton($button) {
    $button.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
}
try {
    foreach ($name in 'work-sky.ps1','work-files.ps1','work-cycles.ps1','work-cycle-view.ps1','pikachu.png') {
        Copy-Item -LiteralPath (Join-Path $source $name) -Destination $testRoot
    }
    $code = Get-Content -LiteralPath (Join-Path $source 'work-notes.ps1') -Raw -Encoding UTF8
    $app = Join-Path $testRoot 'app.ps1'
    if (-not $code.Contains('[void]$window.ShowDialog()')) { throw 'Unexpected startup code' }
    [IO.File]::WriteAllText($app,$code.Replace('[void]$window.ShowDialog()',''),[Text.UTF8Encoding]::new($true))
    $todayKey = [datetime]::Today.ToString('yyyy-MM-dd')
    $oldKey = [datetime]::Today.AddDays(-1).ToString('yyyy-MM-dd')
    $legacy = @{
        _carryDate=$oldKey; _fileDomains=@('测试'); _files=@()
        $oldKey=@(@{ text='原任务';done=$false;created=$oldKey;subs=@(@{text='子任务';done=$true})
                     updates=@(@{at="$oldKey 10:00";text='保留这条历史记录'}) })
    }
    $testFile = Join-Path $testRoot 'work-notes-data.json'
    [IO.File]::WriteAllText($testFile,(ConvertTo-Json -InputObject $legacy -Depth 12))
    . $app
    $signalTimer.Stop()
    Assert-Notes ($taskTabs.Items.Count -eq 5 -and $taskTabs.Items[1] -eq $cycleTab) 'five tabs'
    $carried = (Get-List $todayKey)[0]
    Assert-Notes ($carried.carry.origin -eq $oldKey -and $carried.subs[0].done -and $carried.updates.Count -eq 1) 'legacy carry'
    Assert-Notes ((Get-CycleKey ([datetime]'2026-12-21 09:29')) -eq '2026-12-17') 'Monday before'
    Assert-Notes ((Get-CycleKey ([datetime]'2026-12-21 09:30')) -eq '2026-12-21') 'Monday after'
    Assert-Notes ((Get-CycleKey ([datetime]'2026-12-24 09:29')) -eq '2026-12-21') 'Thursday before'
    Assert-Notes ((Get-CycleKey ([datetime]'2026-12-24 09:30')) -eq '2026-12-24') 'Thursday after'
    Assert-Notes ((Get-CycleKey ([datetime]'2027-01-02')) -eq '2026-12-31') 'year boundary'
    $global:notes['_meetingTime'] = '10:15'
    Assert-Notes ((Get-CycleKey ([datetime]'2026-12-24 10:14')) -eq '2026-12-21') 'custom meeting time'
    $global:notes['_meetingTime'] = '09:30'
    $key = $script:cycleKey
    $m = [pscustomobject]@{ id='demo1'; kind='main'; title='定位瓶颈'; expected='预期贡献'; actual=''; snapshot=@() }
    $g = [pscustomobject]@{ id='demo2'; kind='growth'; title='学习分析'; expected='读图'; actual='个人练习'; snapshot=@() }
    Set-CycleGoal (Get-WorkCycle) $m
    Set-CycleGoal (Get-WorkCycle) $g
    Render-AllTasks
    Assert-Notes ($DailyPage.InputGoal.Tag.id -eq $m.id -and $DailyPage.Hero.Content) 'pinned main'
    $links = @(Get-CycleLinks (Get-WorkCycle))
    Assert-Notes (($links.role -join ',') -eq 'main,support,growth,loose') 'roles'
    $InputBox.Text = '对齐基线'
    Invoke-NoteButton $AddBtn
    $main = (Get-List $todayKey)[1]
    Assert-Notes ($main.goalId -eq $m.id -and $main.goalRole -eq 'main') 'today composer'
    $TodoPage.InputBox.Text = '汇总数据'
    Add-UndatedTask $TodoPage
    $todo = (Get-List $TodoKey)[0]
    Assert-Notes (-not $todo.goalId) 'unassigned To Do'
    Set-TaskGoal $TodoKey @($todo) $links[0]
    Set-TaskGoal $todayKey @($carried) $links[1]
    Add-LinkedTask $todayKey '练习读图' $links[2]
    $practice = (Get-List $todayKey)[2]
    $practice.done = $true
    $main.done = $true
    $time = "$key 10:00"
    [void]$carried.subs[0].updates.Add([pscustomobject]@{at=$time; text='子任务结论'})
    [void]$todo.updates.Add([pscustomobject]@{at=$time; text='进展内容'})
    $stat = Get-GoalStats (Get-WorkCycle) $m
    Assert-Notes ($stat.Total -eq 2 -and $stat.Done -eq 1 -and $stat.Pending.Count -eq 1) 'main excludes growth and support'
    $draft = '草稿'
    $script:updateDrafts[$todo] = $draft
    $btn = New-ScheduleButton $stat.Pending[0]
    Invoke-NoteButton $btn
    $scheduled = (Get-List $todayKey)[3]
    Assert-Notes ((Get-List $TodoKey).Count -eq 0 -and $scheduled.updates.Count -eq 1 -and $script:updateDrafts[$scheduled] -eq $draft) 'schedule with progress and draft'
    Invoke-NoteButton $btn
    Assert-Notes ((Get-List $todayKey).Count -eq 4) 'no duplicate on stale action'
    Set-TaskGoal $todayKey @($main,$scheduled) $links[1]
    Assert-Notes ($main.goalRole -eq 'support' -and $scheduled.goalRole -eq 'support') 'batch link'
    Set-TaskGoal $todayKey @($main,$scheduled) $links[0]
    $original = $dataFile
    $dataFile = Join-Path $testRoot 'absent\file.json'
    $failed = $false
    try { Set-TaskGoal $todayKey @($main,$scheduled) $links[2] } catch { $failed = $true }
    $dataFile = $original
    Assert-Notes ($failed -and $main.goalId -eq $m.id -and $scheduled.goalRole -eq 'main') 'rollback on save failure'
    Assert-Notes (-not (Get-MeetingDraft (Get-WorkCycle))) 'completion does not fabricate results'
    Render-AllTasks
    Open-CyclePage
    Assert-Notes ($window.FindName('GoalList').Children.Count -eq 2) 'render goal cards'
    Open-Today
    Show-MeetingPane
    $quoted = @(Get-GoalRows (Get-WorkCycle) $m -WithProgress | ForEach-Object { $_.quotes })
    Assert-Notes ('子任务结论' -in $quoted.text -and '进展内容' -in $quoted.text) 'child and parent progress'
    $quoteBtn = $TaskList.Children[6].Children[1].Children[0]
    Assert-Notes ($quoteBtn.Content -eq '引用') 'quote beside progress'
    Invoke-NoteButton $quoteBtn
    $cycle = Get-WorkCycle
    $draftText = Get-MeetingDraft $cycle
    Assert-Notes ($draftText.Contains('进展内容') -and $draftText -notmatch '个人练习|预期贡献') 'actual contribution only'
    Assert-Notes (-not (Add-GoalQuote $cycle $cycle.goals[0] '进展内容')) 'no repeat citation'
    $cycle.includeGrowth = $true
    Set-WorkCycle $cycle
    Assert-Notes ((Get-MeetingDraft $cycle).Contains('个人练习')) 'growth by opt-in'
    Hide-MeetingPane
    $window.Close()
    . $app
    $signalTimer.Stop()
    $cycle = Get-WorkCycle
    Assert-Notes ($cycle.goals.Count -eq 2 -and $cycle.goals[0].actual -eq '进展内容' -and $cycle.includeGrowth) 'reload cycle and draft'
    Assert-Notes ($global:notes['_fileDomains'][0] -eq '测试' -and (Get-List $todayKey)[0].updates[0].text -eq '保留这条历史记录') 'legacy files and comments'
    $legacyText = '旧记录第一行' + [Environment]::NewLine + '第二行不拆开'
    $legacyGoal = [pscustomobject]@{ expected=$legacyText; actual='旧结果' }
    $oldPoints = @(Get-ContributionPoints $legacyGoal 'expected')
    Assert-Notes ($oldPoints.Count -eq 1 -and $oldPoints[0] -ceq $legacyText) 'legacy paragraph stays intact'
    $secondMain = [pscustomobject]@{
        id='demo3'; kind='main'; title='第二条主线'; snapshot=@()
        expected=@('计划一','计划二'); actual=@('结论一','结论二')
    }
    Set-CycleGoal $cycle $secondMain
    $cycle = Get-WorkCycle
    $cycle.focus = $secondMain.id
    Set-WorkCycle $cycle
    Render-AllTasks
    $ordered = @(Get-MainGoals $cycle)
    Assert-Notes (($ordered.id -join ',') -eq 'demo3,demo1') 'pin first with all main goals present'
    Assert-Notes ($DailyPage.InputGoal.Tag.id -eq 'demo3' -and $DailyPage.InputGoal.Content -match '主线 2') 'new default with stable main number'
    $rows = $DailyPage.Hero.Content.Tag.Content.Children
    $chips = @(foreach ($row in $rows) {
        if ($row -is [Windows.Controls.DockPanel] -and $row.Children[1] -is [Windows.Controls.DockPanel]) {
            $row.Children[1].Children[0]
        }
    })
    Assert-Notes ($chips.Count -eq 2 -and $chips[0].Tag.id -eq 'demo3' -and $chips[1].Tag.id -eq 'demo1') 'both main rows visible, growth excluded'
    Invoke-NoteButton $chips[1]
    Assert-Notes ($DailyPage.InputGoal.Tag.id -eq 'demo1') 'pick any displayed main goal'
    Assert-Notes ((Get-RoleCaption $cycle 'demo1' 'support') -eq '支撑 1') 'support label tracks main number'
    Assert-Notes ((Format-Contribution $secondMain 'expected') -match '1\. 计划一\r?\n2\. 计划二') 'numbered expected points'
    $entry = '核对两组结果' + [Environment]::NewLine + '第二行明细'
    Assert-Notes (Add-GoalQuote $cycle $secondMain $entry) 'append multi-line citation'
    $cycle = Get-WorkCycle
    $updated = Get-CycleGoal $cycle 'demo3'
    Assert-Notes ($updated.actual.Count -eq 3 -and $updated.actual[2] -ceq $entry) 'citation stays one point'
    Assert-Notes (-not (Add-GoalQuote $cycle $updated $entry)) 'duplicate multi-line citation ignored'
    Assert-Notes ($cycle.goals[0].actual.Count -eq 1 -and $updated.expected.Count -eq 2) 'other goal and expectations unchanged'
    $draftText = Get-MeetingDraft $cycle
    Assert-Notes ($draftText -notmatch '计划一|计划二' -and $draftText -match '• 结论一\r?\n  • 结论二\r?\n  • 核对两组结果') 'meeting draft preserves bullets'
    $window.Close()
    . $app
    $signalTimer.Stop()
    $cycle = Get-WorkCycle
    $reloaded = Get-CycleGoal $cycle 'demo3'
    Assert-Notes ($cycle.focus -eq 'demo3' -and $reloaded.expected.Count -eq 2 -and $reloaded.actual.Count -eq 3 -and $reloaded.actual[2] -ceq $entry) 'points and pin persist after restart'
    $nextDay = [datetime]::Today.AddDays(1).ToString('yyyy-MM-dd')
    Invoke-DailyCarry $nextDay
    $after = Get-GoalStats $cycle $cycle.goals[0]
    Assert-Notes ($after.Total -eq 2 -and $after.Done -eq 1 -and (Get-List $nextDay)[1].goalId -eq 'demo1') 'carry counted once'
    [void](Sync-WorkCycle ((Get-CycleDate $key 1).AddHours(10)))
    $history = Get-WorkCycle $key
    Assert-Notes ($history.closed -and $history.goals[0].snapshot.Count -eq 3 -and (Get-WorkCycle).goals.Count -eq 0) 'archive at next meeting'
    $current = (Get-List $nextDay)[1]
    Set-TaskGoal $nextDay @($current) $links[3]
    $current.done = $true
    Save-Notes
    $past = Get-GoalStats $history $history.goals[0]
    Assert-Notes ($past.Total -eq 2 -and $past.Done -eq 1) 'history stays frozen after rebind'
    $json = Get-Content -LiteralPath $testFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Notes ($json._cycles[0].goals[0].snapshot.Count -eq 3) 'serialized archive'
    Assert-Notes ($json._cycles[0].goals[2].actual.Count -eq 3 -and $json._cycles[0].goals[2].expected.Count -eq 2) 'archived points preserve order and count'
    "PASS $checked checks"
} finally {
    if ($window -and $window.IsLoaded) { $window.Close() }
    if ($signalTimer) { $signalTimer.Stop() }
    if ($showToday) { $showToday.Dispose() }
    $testRoot = (Resolve-Path -LiteralPath $testRoot).Path
    if ((Split-Path $testRoot -Parent) -eq (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\') -and
        (Split-Path $testRoot -Leaf) -match '^work-notes-test-[0-9a-f]{32}$') {
        Remove-Item -LiteralPath $testRoot -Recurse -Force
    }
}
