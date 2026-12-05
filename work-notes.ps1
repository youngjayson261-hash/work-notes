Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Windows.Forms

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$dataFile = Join-Path $scriptDir 'work-notes-data.json'
$OngoingKey = '_ongoing'
$script:hideDailyDone = $false
$script:hideOngoingDone = $false

# ================= 数据读写 =================
$global:notes = @{}
if (Test-Path $dataFile) {
    try {
        $raw = Get-Content $dataFile -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($p in $raw.PSObject.Properties) {
            $list = New-Object System.Collections.ArrayList
            foreach ($item in @($p.Value)) {
                $subs = New-Object System.Collections.ArrayList
                if ($null -ne $item.subs) {
                    foreach ($s in @($item.subs)) {
                        [void]$subs.Add([pscustomobject]@{ text = [string]$s.text; done = [bool]$s.done })
                    }
                }
                [void]$list.Add([pscustomobject]@{
                    text    = [string]$item.text
                    done    = [bool]$item.done
                    created = [string]$item.created
                    subs    = $subs
                })
            }
            $global:notes[$p.Name] = $list
        }
    } catch {}
}

function Save-Notes {
    $obj = [ordered]@{}
    foreach ($k in $global:notes.Keys) {
        $arr = @()
        foreach ($i in $global:notes[$k]) {
            $subsArr = @()
            foreach ($s in $i.subs) { $subsArr += [pscustomobject]@{ text = $s.text; done = [bool]$s.done } }
            $arr += [pscustomobject]@{
                text    = $i.text
                done    = [bool]$i.done
                created = [string]$i.created
                subs    = $subsArr
            }
        }
        $obj[$k] = $arr
    }
    $json = ConvertTo-Json $obj -Depth 6
    [System.IO.File]::WriteAllText($dataFile, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Get-List($key) {
    if (-not $global:notes.ContainsKey($key)) {
        $global:notes[$key] = New-Object System.Collections.ArrayList
    }
    Write-Output -NoEnumerate $global:notes[$key]
}

function New-TaskObj($text, $created) {
    return [pscustomobject]@{
        text    = $text
        done    = $false
        created = $created
        subs    = (New-Object System.Collections.ArrayList)
    }
}

function Get-ProgressText($task) {
    $total = $task.subs.Count
    if ($total -eq 0) { return '' }
    $d = 0
    foreach ($s in $task.subs) { if ($s.done) { $d++ } }
    if ($d -eq $total) { return [char]0x2713 + " $d/$total" }
    return "$d/$total"
}

function Test-TaskFullyDone($task) {
    if (-not [bool]$task.done) { return $false }
    foreach ($sub in $task.subs) {
        if (-not [bool]$sub.done) { return $false }
    }
    return $true
}

function Get-HiddenTaskCount($list) {
    $count = 0
    foreach ($task in $list) {
        if (Test-TaskFullyDone $task) { $count++ }
    }
    return $count
}

$script:currentDate = Get-Date -Format 'yyyy-MM-dd'

# ================= 界面 =================
[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="工作便签" Width="420" Height="580" Topmost="True"
        WindowStartupLocation="Manual" ResizeMode="CanResizeWithGrip"
        Background="#FFF8DC" FontFamily="Microsoft YaHei" FontSize="13">
    <Grid Margin="12">
        <TabControl BorderThickness="0" Background="#FFF8DC">
            <TabItem Header="今日事项" FontWeight="Bold">
                <Grid Margin="0,10,0,0" Background="#FFF8DC">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>
                    <DockPanel Grid.Row="0" Margin="0,0,0,8">
                        <Button x:Name="PrevDay" Content="&#x25C0;" Width="28" DockPanel.Dock="Left"/>
                        <Button x:Name="NextDay" Content="&#x25B6;" Width="28" DockPanel.Dock="Right"/>
                        <Button x:Name="TodayBtn" Content="回到今天" DockPanel.Dock="Right" Margin="4,0" Padding="6,0"/>
                        <TextBlock x:Name="DateText" VerticalAlignment="Center" HorizontalAlignment="Center" FontWeight="Bold" FontSize="14"/>
                    </DockPanel>
                    <Grid Grid.Row="1" Margin="0,0,0,8">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <TextBox x:Name="InputBox" Height="30" VerticalContentAlignment="Center" Padding="6,0" BorderBrush="#D9C97A"/>
                        <Button x:Name="AddBtn" Grid.Column="1" Content="添加" Width="56" Height="30" Margin="6,0,0,0" Background="#FFD966" BorderBrush="#D9C97A"/>
                    </Grid>
                    <Border Grid.Row="2" Background="White" BorderBrush="#E0D9B0" BorderThickness="1" CornerRadius="6" Padding="8">
                        <ScrollViewer VerticalScrollBarVisibility="Auto">
                            <StackPanel x:Name="TaskList"/>
                        </ScrollViewer>
                    </Border>
                    <DockPanel Grid.Row="3" Margin="0,8,0,0">
                        <Button x:Name="HideDone" Content="隐藏已完成" DockPanel.Dock="Right" Padding="8,2" Background="#FFE9A8" BorderBrush="#D9C97A"/>
                        <TextBlock x:Name="CountText" VerticalAlignment="Center" Foreground="#8A7D3A"/>
                    </DockPanel>
                </Grid>
            </TabItem>
            <TabItem Header="持续任务" FontWeight="Bold">
                <Grid Margin="0,10,0,0" Background="#FFF8DC">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>
                    <TextBlock Grid.Row="0" Margin="2,0,0,8" Foreground="#8A7D3A" TextWrapping="Wrap"
                        Text="放需要多天推进的事。用「子」拆成子任务，每天挑几件用「今」排进当天清单。"/>
                    <Grid Grid.Row="1" Margin="0,0,0,8">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <TextBox x:Name="OInputBox" Height="30" VerticalContentAlignment="Center" Padding="6,0" BorderBrush="#D9C97A"/>
                        <Button x:Name="OAddBtn" Grid.Column="1" Content="添加" Width="56" Height="30" Margin="6,0,0,0" Background="#FFD966" BorderBrush="#D9C97A"/>
                    </Grid>
                    <Border Grid.Row="2" Background="White" BorderBrush="#E0D9B0" BorderThickness="1" CornerRadius="6" Padding="8">
                        <ScrollViewer VerticalScrollBarVisibility="Auto">
                            <StackPanel x:Name="OTaskList"/>
                        </ScrollViewer>
                    </Border>
                    <DockPanel Grid.Row="3" Margin="0,8,0,0">
                        <Button x:Name="OHideDone" Content="隐藏已完成" DockPanel.Dock="Right" Padding="8,2" Background="#FFE9A8" BorderBrush="#D9C97A"/>
                        <TextBlock x:Name="OCountText" VerticalAlignment="Center" Foreground="#8A7D3A"/>
                    </DockPanel>
                </Grid>
            </TabItem>
        </TabControl>
    </Grid>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$window = [System.Windows.Markup.XamlReader]::Load($reader)

$PrevDay    = $window.FindName('PrevDay')
$NextDay    = $window.FindName('NextDay')
$TodayBtn   = $window.FindName('TodayBtn')
$DateText   = $window.FindName('DateText')
$InputBox   = $window.FindName('InputBox')
$AddBtn     = $window.FindName('AddBtn')
$TaskList   = $window.FindName('TaskList')
$HideDone  = $window.FindName('HideDone')
$CountText  = $window.FindName('CountText')
$OInputBox  = $window.FindName('OInputBox')
$OAddBtn    = $window.FindName('OAddBtn')
$OTaskList  = $window.FindName('OTaskList')
$OHideDone = $window.FindName('OHideDone')
$OCountText = $window.FindName('OCountText')

# ================= 小控件工厂 =================
function New-SmallButton($label, $tip) {
    $b = New-Object System.Windows.Controls.Button
    $b.Content = $label
    $b.Width = 24
    $b.Height = 22
    $b.FontSize = 11
    $b.Margin = '2,0,0,0'
    $b.Background = '#FFF3C4'
    $b.BorderBrush = '#E0D9B0'
    $b.VerticalAlignment = 'Top'
    if ($tip) { $b.ToolTip = $tip }
    return $b
}

function New-StyledText($text, $done) {
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $text
    $tb.TextWrapping = 'Wrap'
    $tb.Margin = '2,0'
    if ($done) {
        $tb.TextDecorations = [System.Windows.TextDecorations]::Strikethrough
        $tb.Foreground = '#A89B5F'
    }
    return $tb
}

# ================= 事件处理（共用，通过 Tag 区分对象） =================
$onTaskToggle = {
    param($s, $e)
    $task = $s.Tag.Task
    $v = [bool]$s.IsChecked
    $task.done = $v
    foreach ($sub in $task.subs) { $sub.done = $v }
    Save-Notes
    Render-Daily
    Render-Ongoing
}

$onSubToggle = {
    param($s, $e)
    $tag = $s.Tag
    $tag.Sub.done = [bool]$s.IsChecked
    $all = $true
    foreach ($x in $tag.Task.subs) { if (-not $x.done) { $all = $false; break } }
    if ($tag.Task.subs.Count -gt 0) { $tag.Task.done = $all }
    Save-Notes
    Render-Daily
    Render-Ongoing
}

$onDeleteTask = {
    param($s, $e)
    $l = Get-List $s.Tag.Key
    $l.Remove($s.Tag.Task)
    Save-Notes
    Render-Daily
    Render-Ongoing
}

$onDeleteSub = {
    param($s, $e)
    $s.Tag.Task.subs.Remove($s.Tag.Sub)
    Save-Notes
    Render-Daily
    Render-Ongoing
}

$onAddSub = {
    param($s, $e)
    $task = $s.Tag.Task
    $text = Show-InputDialog '添加子任务' ('为「' + $task.text + '」添加子任务：')
    if ($text) {
        [void]$task.subs.Add([pscustomobject]@{ text = $text; done = $false })
        Save-Notes
        Render-Daily
        Render-Ongoing
    }
}

$onEditTask = {
    param($s, $e)
    $task = $s.Tag.Task
    $text = Show-InputDialog '编辑任务' '任务内容：' $task.text
    if ($text) {
        $task.text = $text
        Save-Notes
        Render-Daily
        Render-Ongoing
    }
}

$onEditSub = {
    param($s, $e)
    $tag = $s.Tag
    $text = Show-InputDialog '编辑子任务' '子任务内容：' $tag.Sub.text
    if ($text) {
        $tag.Sub.text = $text
        Save-Notes
        Render-Daily
        Render-Ongoing
    }
}

$onToOngoing = {
    param($s, $e)
    $tag = $s.Tag
    $l = Get-List $tag.Key
    $l.Remove($tag.Task)
    $tag.Task.created = $tag.Key
    [void](Get-List $OngoingKey).Add($tag.Task)
    Save-Notes
    Render-Daily
    Render-Ongoing
}

$onToToday = {
    param($s, $e)
    $tag = $s.Tag
    $copy = New-TaskObj $tag.Task.text ''
    foreach ($sub in $tag.Task.subs) {
        [void]$copy.subs.Add([pscustomobject]@{ text = $sub.text; done = $false })
    }
    [void](Get-List (Get-Date -Format 'yyyy-MM-dd')).Add($copy)
    Save-Notes
    Render-Daily
    Render-Ongoing
}

# ================= 渲染 =================
function Render-TaskList($panel, $listKey, $isOngoing, $hintText, $hideDone) {
    $panel.Children.Clear()
    $list = Get-List $listKey
    if ($list.Count -eq 0) {
        $hint = New-Object System.Windows.Controls.TextBlock
        $hint.Text = $hintText
        $hint.Foreground = '#B0A45E'
        $hint.Margin = '4,8'
        [void]$panel.Children.Add($hint)
        return
    }

    $visibleTasks = New-Object System.Collections.ArrayList
    foreach ($task in @($list.ToArray())) {
        if (-not ($hideDone -and (Test-TaskFullyDone $task))) {
            [void]$visibleTasks.Add($task)
        }
    }
    if ($visibleTasks.Count -eq 0) {
        $hint = New-Object System.Windows.Controls.TextBlock
        $hint.Text = "已完成的 $($list.Count) 项已隐藏，点「显示已完成」可重新打开"
        $hint.Foreground = '#B0A45E'
        $hint.TextWrapping = 'Wrap'
        $hint.Margin = '4,8'
        [void]$panel.Children.Add($hint)
        return
    }

    foreach ($task in $visibleTasks) {
        $tag = @{ Task = $task; Key = $listKey }
        $block = New-Object System.Windows.Controls.StackPanel

        $row = New-Object System.Windows.Controls.DockPanel
        $row.Margin = '0,4,0,1'

        $del = New-SmallButton 'x' '删除任务'
        $del.Tag = $tag
        $del.Add_Click($onDeleteTask)
        [System.Windows.Controls.DockPanel]::SetDock($del, 'Right')
        [void]$row.Children.Add($del)

        if ($isOngoing) {
            $move = New-SmallButton '今' '复制到今天的清单'
            $move.Add_Click($onToToday)
        } else {
            $move = New-SmallButton '续' '移到持续任务（多天推进的事）'
            $move.Add_Click($onToOngoing)
        }
        $move.Tag = $tag
        [System.Windows.Controls.DockPanel]::SetDock($move, 'Right')
        [void]$row.Children.Add($move)

        $editBtn = New-SmallButton '改' '编辑任务'
        $editBtn.Tag = $tag
        $editBtn.Add_Click($onEditTask)
        [System.Windows.Controls.DockPanel]::SetDock($editBtn, 'Right')
        [void]$row.Children.Add($editBtn)

        $subBtn = New-SmallButton '子' '添加子任务'
        $subBtn.Tag = $tag
        $subBtn.Add_Click($onAddSub)
        [System.Windows.Controls.DockPanel]::SetDock($subBtn, 'Right')
        [void]$row.Children.Add($subBtn)

        $badge = New-Object System.Windows.Controls.TextBlock
        $badge.Text = Get-ProgressText $task
        $badge.FontSize = 11
        $badge.VerticalAlignment = 'Center'
        $badge.Margin = '4,0,0,0'
        if ($task.subs.Count -gt 0 -and $task.done) { $badge.Foreground = '#4E9A51' } else { $badge.Foreground = '#8A7D3A' }
        [System.Windows.Controls.DockPanel]::SetDock($badge, 'Right')
        [void]$row.Children.Add($badge)

        $cb = New-Object System.Windows.Controls.CheckBox
        $cb.VerticalContentAlignment = 'Center'
        $cb.Tag = $tag
        $cb.Content = New-StyledText $task.text ([bool]$task.done)
        $cb.IsChecked = [bool]$task.done
        $cb.Add_Checked($onTaskToggle)
        $cb.Add_Unchecked($onTaskToggle)
        [void]$row.Children.Add($cb)

        [void]$block.Children.Add($row)

        foreach ($sub in @($task.subs.ToArray())) {
            if ($hideDone -and [bool]$sub.done) { continue }
            $srow = New-Object System.Windows.Controls.DockPanel
            $srow.Margin = '26,1,0,1'

            $sedit = New-SmallButton '改' '编辑子任务'
            $sedit.Width = 20
            $sedit.Height = 20
            $sedit.Tag = @{ Task = $task; Sub = $sub; Key = $listKey }
            $sedit.Add_Click($onEditSub)
            [System.Windows.Controls.DockPanel]::SetDock($sedit, 'Right')
            [void]$srow.Children.Add($sedit)

            $sdel = New-SmallButton 'x' '删除子任务'
            $sdel.Width = 20
            $sdel.Height = 20
            $sdel.Tag = @{ Task = $task; Sub = $sub; Key = $listKey }
            $sdel.Add_Click($onDeleteSub)
            [System.Windows.Controls.DockPanel]::SetDock($sdel, 'Right')
            [void]$srow.Children.Add($sdel)

            $scb = New-Object System.Windows.Controls.CheckBox
            $scb.VerticalContentAlignment = 'Center'
            $scb.Tag = @{ Task = $task; Sub = $sub; Key = $listKey }
            $scb.Content = New-StyledText $sub.text ([bool]$sub.done)
            $scb.IsChecked = [bool]$sub.done
            $scb.Add_Checked($onSubToggle)
            $scb.Add_Unchecked($onSubToggle)
            [void]$srow.Children.Add($scb)

            [void]$block.Children.Add($srow)
        }

        [void]$panel.Children.Add($block)

        $sep = New-Object System.Windows.Controls.Border
        $sep.Height = 1
        $sep.Background = '#F0E8C0'
        $sep.Margin = '0,2'
        [void]$panel.Children.Add($sep)
    }
}

function Update-Count {
    $list = Get-List $script:currentDate
    $done = @($list | Where-Object { $_.done }).Count
    $text = "共 $($list.Count) 项 · 已完成 $done"
    if ($script:hideDailyDone) {
        $hidden = Get-HiddenTaskCount $list
        $text += " · 隐藏 $hidden"
    }
    $CountText.Text = $text
}

function Update-OCount {
    $list = Get-List $OngoingKey
    $done = @($list | Where-Object { $_.done }).Count
    $text = "共 $($list.Count) 项 · 已完成 $done"
    if ($script:hideOngoingDone) {
        $hidden = Get-HiddenTaskCount $list
        $text += " · 隐藏 $hidden"
    }
    $OCountText.Text = $text
}

function Update-HideButtons {
    if ($script:hideDailyDone) {
        $HideDone.Content = '显示已完成'
        $HideDone.ToolTip = '重新显示已完成的任务，可取消勾选继续处理'
    } else {
        $HideDone.Content = '隐藏已完成'
        $HideDone.ToolTip = '暂时隐藏已划掉的任务，不会删除'
    }
    if ($script:hideOngoingDone) {
        $OHideDone.Content = '显示已完成'
        $OHideDone.ToolTip = '重新显示已完成的任务，可取消勾选继续处理'
    } else {
        $OHideDone.Content = '隐藏已完成'
        $OHideDone.ToolTip = '暂时隐藏已划掉的任务，不会删除'
    }
}

function Render-Daily {
    $today = Get-Date -Format 'yyyy-MM-dd'
    $suffix = ''
    if ($script:currentDate -eq $today) { $suffix = ' (今天)' }
    $d = [datetime]::ParseExact($script:currentDate, 'yyyy-MM-dd', $null)
    $weekNames = @('周日','周一','周二','周三','周四','周五','周六')
    $DateText.Text = $script:currentDate + ' ' + $weekNames[[int]$d.DayOfWeek] + $suffix
    Render-TaskList $TaskList $script:currentDate $false '还没有事项，在上方输入后按回车添加' $script:hideDailyDone
    Update-Count
}

function Render-Ongoing {
    Render-TaskList $OTaskList $OngoingKey $true '还没有持续任务，在上方输入后按回车添加' $script:hideOngoingDone
    Update-OCount
}

# ================= 输入对话框 =================
function Show-InputDialog($title, $label, $default = '') {
    $script:dialogValue = $null
    $w = New-Object System.Windows.Window
    $w.Title = $title
    $w.Width = 360
    $w.Height = 165
    $w.WindowStartupLocation = 'CenterOwner'
    $w.Owner = $window
    $w.Background = '#FFF8DC'
    $w.FontFamily = 'Microsoft YaHei'
    $w.FontSize = 13
    $w.ResizeMode = 'NoResize'

    $sp = New-Object System.Windows.Controls.StackPanel
    $sp.Margin = '14'

    $lbl = New-Object System.Windows.Controls.TextBlock
    $lbl.Text = $label
    $lbl.TextWrapping = 'Wrap'
    [void]$sp.Children.Add($lbl)

    $tb = New-Object System.Windows.Controls.TextBox
    $tb.Height = 28
    $tb.Margin = '0,10'
    $tb.Padding = '4,0'
    $tb.VerticalContentAlignment = 'Center'
    $tb.BorderBrush = '#D9C97A'
    $tb.Text = [string]$default
    [void]$sp.Children.Add($tb)

    $bp = New-Object System.Windows.Controls.StackPanel
    $bp.Orientation = 'Horizontal'
    $bp.HorizontalAlignment = 'Right'

    $ok = New-Object System.Windows.Controls.Button
    $ok.Content = '确定'
    $ok.Width = 64
    $ok.Height = 26
    $ok.Margin = '0,0,8,0'
    $ok.IsDefault = $true
    $ok.Background = '#FFD966'
    $ok.BorderBrush = '#D9C97A'
    $ok.Tag = @{ Box = $tb; Win = $w }
    $ok.Add_Click({ param($s, $e) $script:dialogValue = $s.Tag.Box.Text; $s.Tag.Win.Close() })
    [void]$bp.Children.Add($ok)

    $cancel = New-Object System.Windows.Controls.Button
    $cancel.Content = '取消'
    $cancel.Width = 64
    $cancel.Height = 26
    $cancel.IsCancel = $true
    $cancel.Tag = $w
    $cancel.Add_Click({ param($s, $e) $s.Tag.Close() })
    [void]$bp.Children.Add($cancel)

    [void]$sp.Children.Add($bp)
    $w.Content = $sp
    [void]$tb.Focus()
    $tb.SelectAll()
    [void]$w.ShowDialog()
    if ($script:dialogValue) {
        $v = $script:dialogValue.Trim()
        if ($v) { return $v }
    }
    return $null
}

# ================= 添加 / 顶部按钮 =================
function Add-Task {
    $text = $InputBox.Text.Trim()
    if ($text -eq '') { return }
    [void](Get-List $script:currentDate).Add((New-TaskObj $text ''))
    Save-Notes
    $InputBox.Text = ''
    Render-Daily
    [void]$InputBox.Focus()
}

function Add-OngoingTask {
    $text = $OInputBox.Text.Trim()
    if ($text -eq '') { return }
    [void](Get-List $OngoingKey).Add((New-TaskObj $text (Get-Date -Format 'yyyy-MM-dd')))
    Save-Notes
    $OInputBox.Text = ''
    Render-Ongoing
    [void]$OInputBox.Focus()
}

$AddBtn.Add_Click({ Add-Task })
$InputBox.Add_KeyDown({ if ($_.Key -eq 'Return') { Add-Task } })
$OAddBtn.Add_Click({ Add-OngoingTask })
$OInputBox.Add_KeyDown({ if ($_.Key -eq 'Return') { Add-OngoingTask } })
$PrevDay.Add_Click({
    $d = [datetime]::ParseExact($script:currentDate, 'yyyy-MM-dd', $null)
    $script:currentDate = $d.AddDays(-1).ToString('yyyy-MM-dd')
    Render-Daily
})
$NextDay.Add_Click({
    $d = [datetime]::ParseExact($script:currentDate, 'yyyy-MM-dd', $null)
    $script:currentDate = $d.AddDays(1).ToString('yyyy-MM-dd')
    Render-Daily
})
$TodayBtn.Add_Click({
    $script:currentDate = Get-Date -Format 'yyyy-MM-dd'
    Render-Daily
})
$HideDone.Add_Click({
    $script:hideDailyDone = -not $script:hideDailyDone
    Update-HideButtons
    Render-Daily
})
$OHideDone.Add_Click({
    $script:hideOngoingDone = -not $script:hideOngoingDone
    Update-HideButtons
    Render-Ongoing
})

$workArea = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$window.Left = $workArea.Right - $window.Width - 24
$window.Top = $workArea.Bottom - $window.Height - 24

Update-HideButtons
Render-Daily
Render-Ongoing
[void]$InputBox.Focus()
[void]$window.ShowDialog()