# 周期由两次组会之间的本机时间确定。跨日顺延和切换组会各自独立。
$script:cycleLabels = @{ main = '主线'; support = '支撑'; growth = '成长'; loose = '临时' }
$script:cycleColors = @{
    main = @('#285FC0','#E6F0FF'); support = @('#7455A6','#F1EBFF')
    growth = @('#237557','#E5F5ED'); loose = @('#596F8D','#F2F6FC')
}
$script:cycleKey = ''
$script:viewCycle = ''
$script:cycleFolded = $false
$script:cycleReport = $false
$script:reportDocked = $false

function Get-MeetingTime {
    $time = $global:notes['_meetingTime']
    if ($time -match '^(?:[01]\d|2[0-3]):[0-5]\d$') { return $time }
    return '09:30'
}

function Get-CycleKey([datetime]$now) {
    $day = $now.Date
    if ($now.ToString('HH:mm') -lt (Get-MeetingTime)) { $day = $day.AddDays(-1) }
    $fromMonday = ([int]$day.DayOfWeek + 6) % 7
    if ($fromMonday -ge 3) { $fromMonday -= 3 }
    return $day.AddDays(-$fromMonday).ToString('yyyy-MM-dd')
}

function Get-CycleDate([string]$key, [int]$direction = 0) {
    $start = [datetime]::ParseExact($key, 'yyyy-MM-dd', $null)
    $mon = $start.DayOfWeek -eq 'Monday'
    if ($direction -gt 0) { return $start.AddDays($(if ($mon) { 3 } else { 4 })) }
    if ($direction -lt 0) { return $start.AddDays($(if ($mon) { -4 } else { -3 })) }
    return $start
}

function Format-CycleDate([datetime]$day) {
    return $day.ToString('M月d日 ddd',[Globalization.CultureInfo]::GetCultureInfo('zh-CN'))
}

function Get-WorkCycle([string]$key = $script:cycleKey) {
    foreach ($cycle in $global:notes['_cycles']) {
        if ($cycle.start -eq $key) { return $cycle }
    }
    return [pscustomobject]@{ start=$key; goals=@(); focus=''; includeGrowth=$false; closed=$false }
}

function Get-CycleGoal($cycle, $id) {
    foreach ($g in $cycle.goals) { if ($g.id -eq $id) { return $g } }
}

function Get-FocusGoal($cycle) {
    $fallback = $null
    foreach ($g in $cycle.goals) {
        if ($g.kind -ne 'main') { continue }
        if ($cycle.focus -eq $g.id) { return $g }
        if (-not $fallback) { $fallback = $g }
    }
    return $fallback
}

function Get-MainGoals($cycle) {
    $focus = Get-FocusGoal $cycle
    if (-not $focus) { return }
    $focus
    foreach ($g in $cycle.goals) {
        if ($g.kind -eq 'main' -and $g.id -ne $focus.id) { $g }
    }
}

# Use creation order for the short labels. Pinning only affects the display order.
function Get-RoleCaption($cycle, $id, $role) {
    $label = $script:cycleLabels[$role]
    if ($role -notin 'main','support') { return $label }
    $mains = @($cycle.goals | Where-Object { $_.kind -eq 'main' })
    if ($mains.Count -gt 1) {
        for ($i = 0; $i -lt $mains.Count; $i++) {
            if ($mains[$i].id -eq $id) { return "$label $($i + 1)" }
        }
    }
    return $label
}

# Original releases stored one string. Treat it as a single point, including embedded line breaks.
function Get-ContributionPoints($goal, [string]$field) {
    foreach ($item in $goal.$field) {
        if (-not [string]::IsNullOrWhiteSpace($item)) { [string]$item }
    }
}

function Format-Contribution($goal, [string]$field, [switch]$Meeting) {
    $i = 0
    $lines = foreach ($point in (Get-ContributionPoints $goal $field)) {
        $i++
        $marker = if ($Meeting) { '  • ' } else { "$i. " }
        $indent = ' ' * $marker.Length
        $marker + ($point -replace '\r\n?|\n', ([Environment]::NewLine + $indent))
    }
    return $lines -join [Environment]::NewLine
}

function Test-QuotedProgress($goal, [string]$text) {
    $line = $text.Trim()
    if (-not $line) { return $false }
    foreach ($point in (Get-ContributionPoints $goal 'actual')) {
        if ($point.Trim() -ceq $line) { return $true }
    }
    # Earlier versions appended each citation to the same multiline field.
    if ($goal.actual -is [string]) { return ($goal.actual -split '\r\n?|\n') -ccontains $line }
    return $false
}

# Only replace the in-memory state after the same atomic write as a task transfer.
function Set-WorkCycle($cycle, [hashtable]$pending = $global:notes.Clone()) {
    $others = @($pending['_cycles'] | Where-Object { $_ -and $_.start -ne $cycle.start })
    $pending['_cycles'] = $others + @($cycle)
    Save-Notes -Data $pending
    $global:notes = $pending
}

function Set-CycleGoal($cycle, $goal) {
    $next = $cycle.PSObject.Copy()
    $found = $false
    $next.goals = @(foreach ($old in $cycle.goals) {
        if ($old.id -eq $goal.id) { $goal; $found = $true } else { $old }
    })
    if (-not $found) { $next.goals += $goal }
    if (-not $next.focus -and $goal.kind -eq 'main') { $next.focus = $goal.id }
    Set-WorkCycle $next
}

function Get-CycleLinks($cycle) {
    foreach ($goal in $cycle.goals) {
        [pscustomobject]@{ id=$goal.id; role=$goal.kind; name=$goal.title }
        if ($goal.kind -eq 'main') {
            [pscustomobject]@{ id=$goal.id; role='support'; name=$goal.title }
        }
    }
    [pscustomobject]@{ id=''; role='loose'; name='不关联目标' }
}

function Get-LinkedGoal($task) {
    if (-not $task.goalId) { return }
    foreach ($cycle in $global:notes['_cycles']) {
        $g = Get-CycleGoal $cycle $task.goalId
        if ($g) { return $g }
    }
}

function Set-TaskGoal($key, [object[]]$items, $link) {
    if (-not $items.Count) { return }
    $pending = $global:notes.Clone()
    $list = $pending[$key]
    foreach ($t in $items) {
        if ($t.carry.to -or -not $list.Contains($t)) { throw '事项已发生变化，请重新选择。' }
    }
    # Preserve object identity for inline drafts, child rows and the batch selection.
    $before = @(foreach ($t in $items) { @{ task=$t; id=$t.goalId; role=$t.goalRole } })
    try {
        foreach ($t in $items) { $t.goalId = $link.id; $t.goalRole = $link.role }
        Save-Notes -Data $pending
    } catch {
        foreach ($v in $before) { $v.task.goalId = $v.id; $v.task.goalRole = $v.role }
        throw
    }
}

function Remove-CycleGoal($cycle, $goal) {
    if ($cycle.closed) { return }
    $next = $cycle.PSObject.Copy()
    $next.goals = @($cycle.goals | Where-Object { $_.id -ne $goal.id })
    if ($next.focus -eq $goal.id) { $next.focus = '' }
    $linked = @(Get-GoalRows $cycle $goal)
    try {
        foreach ($row in $linked) { $row.task.goalId = ''; $row.task.goalRole = 'loose' }
        Set-WorkCycle $next
    } catch {
        foreach ($row in $linked) { $row.task.goalId = $goal.id; $row.task.goalRole = $row.role }
        throw
    }
}

function Add-LinkedTask([string]$key, [string]$title, $link) {
    $created = if ($key -in $TodoKey,$OngoingKey) { [datetime]::Today.ToString('yyyy-MM-dd') } else { '' }
    $item = New-TaskObj $title $created
    if ($link -and $link.id) {
        $item.goalId = $link.id
        $item.goalRole = $link.role
    }
    $pending = $global:notes.Clone()
    $list = [Collections.ArrayList]::new()
    if ($pending.ContainsKey($key)) { $list.AddRange($pending[$key]) }
    [void]$list.Add($item)
    $pending[$key] = $list
    Save-Notes -Data $pending
    $global:notes = $pending
}

# The last live occurrence is the step. Prior carry records are read-only daily history.
function Get-GoalRows($cycle, $goal, [switch]$WithProgress) {
    if ($cycle.closed) { foreach ($r in $goal.snapshot) { $r }; return }
    $start = $cycle.start + ' ' + (Get-MeetingTime)
    $end = (Get-CycleDate $cycle.start 1).ToString('yyyy-MM-dd') + ' ' + (Get-MeetingTime)
    foreach ($key in ($global:notes.Keys | Sort-Object)) {
        if ($key -notin $TodoKey,$OngoingKey -and $key -notmatch '^\d{4}-\d\d-\d\d$') { continue }
        foreach ($t in $global:notes[$key]) {
            if ($t.carry.to -or $t.goalId -ne $goal.id) { continue }
            $lines = @()
            if ($WithProgress) {
                $lines = @(foreach ($part in @($t) + @($t.subs)) {
                    foreach ($u in $part.updates) {
                        if ($u.at -ge $start -and $u.at -lt $end) {
                            [pscustomobject]@{ source=$part.text; at=$u.at; text=$u.text }
                        }
                    }
                })
            }
            [pscustomobject]@{
                key=$key; task=$t; title=$t.text; role=$t.goalRole
                done=(Test-TaskFullyDone $t); quotes=$lines
            }
        }
    }
}

function Get-GoalStats($cycle, $goal) {
    $rows = @(Get-GoalRows $cycle $goal)
    $steps = @($rows | Where-Object { $_.role -eq $goal.kind })
    $today = [datetime]::Today.ToString('yyyy-MM-dd')
    return @{
        Rows=$rows; Total=$steps.Count
        Done=@($steps | Where-Object { $_.done }).Count
        Today=@($steps | Where-Object { -not $_.done -and $_.key -eq $today })
        Pending=@($steps | Where-Object { -not $_.done -and $_.key -in $TodoKey,$OngoingKey })
    }
}

function Sync-WorkCycle([datetime]$now) {
    $key = Get-CycleKey $now
    if ($script:cycleKey -eq $key) { return $false }
    # Freeze history even when the notebook was closed for several meetings.
    $changed = $false
    $cycles = @(foreach ($c in $global:notes['_cycles']) {
        if ($c.start -ge $key -or $c.closed) { $c; continue }
        $changed = $true
        $frozen = $c.PSObject.Copy()
        $frozen.goals = @(foreach ($goal in $c.goals) {
            $saved = $goal.PSObject.Copy()
            $saved.snapshot = @(Get-GoalRows $c $goal -WithProgress | Select-Object key,title,role,done,quotes)
            $saved
        })
        $frozen.closed = $true
        $frozen
    })
    if ($changed) {
        $pending = $global:notes.Clone()
        $pending['_cycles'] = $cycles
        Save-Notes -Data $pending
        $global:notes = $pending
    }
    $script:cycleKey = $key
    $script:viewCycle = $key
    $script:cycleFolded = $false
    return $true
}

function Add-GoalQuote($cycle, $goal, [string]$text) {
    $line = $text.Trim()
    if (-not $line -or (Test-QuotedProgress $goal $line)) { return $false }
    $next = $goal.PSObject.Copy()
    $next.actual = @(Get-ContributionPoints $goal 'actual') + @($line)
    Set-CycleGoal $cycle $next
    return $true
}

function Get-MeetingDraft($cycle) {
    $end = Get-CycleDate $cycle.start 1
    $lines = @("$(Format-CycleDate $end) 晨会工作记录")
    $n = 0
    foreach ($g in $cycle.goals) {
        if ($g.kind -eq 'growth' -and -not $cycle.includeGrowth) { continue }
        $content = Format-Contribution $g 'actual' -Meeting
        if (-not $content) { continue }
        $n++
        $prefix = if ($g.kind -eq 'growth') { '个人成长 · ' } else { '' }
        $lines += @('',"$n. $prefix$($g.title)",$content)
    }
    if ($n) { return $lines -join [Environment]::NewLine }
}
