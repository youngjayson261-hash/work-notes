# 雾蓝晴空 · 周期目标、今日主线与晨会记录。所有任务操作复用工作便签的清单。
function New-CycleText($text, $size = 13, $color = '#596F8D', [switch]$Bold) {
    $t = [Windows.Controls.TextBlock]::new()
    $t.Text = $text
    $t.FontSize = $size
    $t.Foreground = $color
    $t.TextWrapping = 'Wrap'
    $t.VerticalAlignment = 'Center'
    $t.FontWeight = if ($Bold) { 'Bold' } else { 'Normal' }
    return $t
}

function New-CycleButton($label, $tag, $handler, $fill = 'Transparent') {
    $b = [Windows.Controls.Button]::new()
    $b.Content = $label
    $b.Tag = $tag
    $b.FontSize = 12
    $b.MinHeight = 26
    $b.FontWeight = 'Normal'
    $b.Background = $fill
    $b.Padding = '7,3'
    $b.VerticalAlignment = 'Center'
    $b.Add_Click($handler)
    return $b
}

function Add-CycleRow($panel, $left, $right, $margin = '0,3,0,3') {
    $row = [Windows.Controls.DockPanel]::new()
    $row.Margin = $margin
    if ($right) {
        [Windows.Controls.DockPanel]::SetDock($right, 'Right')
        [void]$row.Children.Add($right)
    }
    [void]$row.Children.Add($left)
    [void]$panel.Children.Add($row)
}

function New-CycleCard($panel, $fill = '#F3F7FD') {
    $card = [Windows.Controls.Border]::new()
    $card.Background = $fill
    $card.CornerRadius = '13'
    $card.Margin = '0,2,0,8'
    $card.Padding = '12,8'
    $card.Child = [Windows.Controls.StackPanel]::new()
    [void]$panel.Children.Add($card)
    return $card.Child
}

function Set-RoleBadge($button,$role,$description,[switch]$Picker, $GoalId='') {
    if (-not $script:cycleLabels.ContainsKey([string]$role)) { $role = 'loose' }
    $button.Content = Get-RoleCaption (Get-WorkCycle) $GoalId $role
    if ($Picker) { $button.Content += ' ▾' }
    $button.Foreground = $script:cycleColors[$role][0]
    $button.Background = $script:cycleColors[$role][1]
    $button.ToolTip = $description
}

function Open-LinkMenu($button, $key, [object[]]$items, $page = $null) {
    $cycle = Get-WorkCycle
    $menu = [Windows.Controls.ContextMenu]::new()
    $menu.FontFamily = $window.FontFamily
    $menu.FontSize = 13
    foreach ($link in (Get-CycleLinks $cycle)) {
        $label = (Get-RoleCaption $cycle $link.id $link.role) + ' · ' + $link.name
        $tag = @{ key=$key; items=$items; link=$link; page=$page }
        Add-TaskMenuAction $menu $label $tag {
            param($sender,$e)
            $d = $sender.Tag
            if ($d.page) {
                $d.page.InputGoal.Tag = $d.link
                Update-GoalPicker $d.page
                [void]$d.page.InputBox.Focus()
                return
            }
            try { Set-TaskGoal $d.key $d.items $d.link }
            catch { Show-Notice "关联未保存。$($_.Exception.Message)"; return }
            Close-TaskSelection
            Render-AllTasks
            Show-Notice "$($d.items.Count) 项 · 已设为$($script:cycleLabels[$d.link.role])"
        }
        $mi = $menu.Items[$menu.Items.Count - 1]
        $mi.Foreground = $script:cycleColors[$link.role][0]
        if ($page) { $mi.IsChecked = $page.InputGoal.Tag.id -eq $link.id -and $page.InputGoal.Tag.role -eq $link.role }
        elseif ($items.Count -eq 1) { $mi.IsChecked = $items[0].goalId -eq $link.id -and $items[0].goalRole -eq $link.role }
    }
    [void]$menu.Items.Add([Windows.Controls.Separator]::new())
    $source = @{ page=$page; key=$key; items=$items }
    Add-TaskMenuAction $menu '＋ 新建周期目标并关联' $source {
        param($sender,$e)
        Edit-CycleGoal (Get-WorkCycle) $null -Source $sender.Tag
    }
    $menu.PlacementTarget = $button
    $menu.Placement = 'Bottom'
    $menu.IsOpen = $true
}

function Update-GoalPicker($page) {
    $pick = $page.InputGoal
    $cycle = Get-WorkCycle
    $isDaily = $page -eq $DailyPage
    $allow = -not $isDaily -or $script:currentDate -eq [datetime]::Today.ToString('yyyy-MM-dd')
    if (-not $allow) { $pick.Tag = $null; $pick.Visibility = 'Collapsed'; return }
    $pick.Visibility = 'Visible'
    $g = Get-CycleGoal $cycle $pick.Tag.id
    if (-not $pick.Tag -or ($pick.Tag.id -and -not $g) -or ($pick.Tag.auto -and $isDaily)) {
        $g = if ($isDaily) { Get-FocusGoal $cycle }
        $pick.Tag = if ($g) { @{ id=$g.id; role='main'; auto=$true } } else { @{ id=''; role='loose'; auto=$true } }
    }
    $desc = if ($g) { '关联目标 · ' + $g.title } else { '选择要关联的周期目标' }
    Set-RoleBadge $pick $pick.Tag.role $desc -Picker -GoalId $pick.Tag.id
}

function Add-GoalBadge($row, $tag, $archived) {
    $t = $tag.Task
    $g = Get-LinkedGoal $t
    if (-not $g -and ($archived -or $tag.Key -notin $TodoKey,$OngoingKey,$script:calendarDay)) { return }
    $button = New-CycleButton '' $tag {
        param($sender,$e)
        Open-LinkMenu $sender $sender.Tag.Key @($sender.Tag.Task)
    }
    $button.MinHeight = 21
    $button.Margin = '3,2,4,0'
    $button.Padding = '5,2'
    $button.FontSize = 11
    $button.VerticalAlignment = 'Top'
    $button.IsEnabled = -not $archived
    if ($g -and -not (Get-CycleGoal (Get-WorkCycle) $g.id)) {
        Set-RoleBadge $button 'loose' ("其他周期 · " + $g.title + '，点击重新关联')
        $button.Content = '跨期'
    } else {
        $tip = if ($g) { $g.title + ' · 更改关联' } else { '关联周期目标' }
        Set-RoleBadge $button $t.goalRole $tip -GoalId $t.goalId
    }
    [Windows.Controls.DockPanel]::SetDock($button,'Right')
    [void]$row.Children.Add($button)
}

# A point is a separate editor, so a pasted paragraph or multi-line citation stays together.
function Update-PointNumbers($panel) {
    for ($i = 0; $i -lt $panel.Children.Count; $i++) {
        $row = $panel.Children[$i]
        $row.FindName('Number').Text = [string]($i + 1)
        [Windows.Automation.AutomationProperties]::SetName($row.FindName('Body'),"$($panel.Tag.Label)第 $($i + 1) 点")
        $row.FindName('Remove').Visibility = if ($panel.Tag.Locked -or $panel.Children.Count -le 1) { 'Collapsed' } else { 'Visible' }
    }
}

function Remove-PointEditor($row) {
    $panel = $row.Parent
    if ($panel.Tag.Locked -or $panel.Children.Count -le 1) { return }
    $index = $panel.Children.IndexOf($row)
    $panel.Children.Remove($row)
    Update-PointNumbers $panel
    $previous = $panel.Children[[math]::Max(0,$index - 1)].FindName('Body')
    [void]$previous.Focus()
    $previous.CaretIndex = $previous.Text.Length
}

function Add-PointEditor($panel, [string]$text = '', [int]$index = -1, [switch]$Focus) {
    $row = $panel.Tag.Template.LoadContent()
    $box = $row.FindName('Body')
    $box.Text = $text
    $box.IsReadOnly = $panel.Tag.Locked
    $row.FindName('Remove').Add_Click({ param($sender,$e) Remove-PointEditor $sender.Parent })
    $box.Add_PreviewKeyDown({
        param($sender,$e)
        if ($sender.IsReadOnly -or [Windows.Input.Keyboard]::Modifiers -ne [Windows.Input.ModifierKeys]::None) { return }
        $row = $sender.Parent
        $panel = $row.Parent
        if ($e.Key -eq 'Return') {
            $e.Handled = $true
            $pos = $sender.SelectionStart
            if (-not $sender.Text.Trim()) { return }
            $rest = $sender.Text.Substring($pos + $sender.SelectionLength)
            $sender.Text = $sender.Text.Substring(0,$pos)
            Add-PointEditor $panel $rest ($panel.Children.IndexOf($row) + 1) -Focus
        } elseif ($e.Key -eq 'Back' -and -not $sender.Text -and $panel.Children.Count -gt 1) {
            $e.Handled = $true
            Remove-PointEditor $row
        }
    })
    if ($index -lt 0) { $index = $panel.Children.Count }
    $panel.Children.Insert($index,$row)
    if ($Focus) {
        Update-PointNumbers $panel
        [void]$box.Focus()
        $box.BringIntoView()
    }
}

function Initialize-PointEditors($dialog, $goal, $field, $label, [bool]$locked) {
    $panel = $dialog.FindName($field)
    $panel.Tag = @{ Label=$label; Locked=$locked; Template=$dialog.Resources['PointEditor'] }
    $button = $dialog.FindName('Add' + $field)
    $button.Tag = $panel
    if ($locked) { $button.Visibility = 'Collapsed' }
    $button.Add_Click({
        param($sender,$e)
        $panel = $sender.Tag
        Add-PointEditor $panel -Focus
    })
    foreach ($point in (Get-ContributionPoints $goal $field)) { Add-PointEditor $panel $point }
    if (-not $panel.Children.Count) { Add-PointEditor $panel }
    Update-PointNumbers $panel
}

function Read-PointEditors($panel) {
    foreach ($row in $panel.Children) {
        $value = $row.FindName('Body').Text
        if (-not [string]::IsNullOrWhiteSpace($value)) { $value }
    }
}

function Edit-CycleGoal($cycle, $goal, [switch]$Actual, $Source = $null) {
    $new = -not $goal
    if ($new) {
        $goal = [pscustomobject]@{
            id=[guid]::NewGuid().ToString('N'); kind='main'; title=''; expected=''; actual=''; snapshot=@()
        }
    }
    [xml]$markup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Width="480"
        SizeToContent="Height" WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        FontFamily="Microsoft YaHei" FontSize="14" Foreground="#1D2F4A" ShowInTaskbar="False">
    <Window.Resources>
        <DataTemplate x:Key="PointEditor">
            <DockPanel Margin="0,0,0,7" LastChildFill="True">
                <Border DockPanel.Dock="Left" Margin="0,6,8,0" Width="23" Height="23" Background="#E9F2FF"
                        CornerRadius="7" VerticalAlignment="Top">
                    <TextBlock Name="Number" HorizontalAlignment="Center" VerticalAlignment="Center"
                               FontSize="12" FontWeight="Bold" Foreground="#285FC0"/>
                </Border>
                <Button Name="Remove" DockPanel.Dock="Right" Content="×" Foreground="#657B99"
                        Width="25" Height="27" Margin="4,3,0,0" VerticalAlignment="Top"
                        FontSize="16" ToolTip="移除这一点，保存后生效" AutomationProperties.Name="移除这一点"/>
                <TextBox Name="Body" BorderBrush="#CADCF1" Padding="7,6" MinHeight="34" MaxLines="5"
                         VerticalScrollBarVisibility="Auto" AcceptsReturn="True" TextWrapping="Wrap"/>
            </DockPanel>
        </DataTemplate>
    </Window.Resources>
    <DockPanel Margin="20,16">
        <StackPanel DockPanel.Dock="Top">
            <DockPanel Margin="0,0,0,13">
                <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
                    <RadioButton Name="Main" Content="主线" GroupName="Kind" Margin="12,3"/>
                    <RadioButton Name="Growth" Content="个人成长" GroupName="Kind" Margin="4,3"/>
                </StackPanel>
                <TextBlock Name="Range" Foreground="#285FC0" VerticalAlignment="Center"/>
            </DockPanel>
            <TextBlock Text="目标" FontWeight="Bold"/>
            <TextBox Name="NameBox" Padding="7" BorderBrush="#CADCF1" Margin="0,6,0,6" MaxLength="100"/>
        </StackPanel>
        <StackPanel DockPanel.Dock="Bottom">
            <TextBlock Name="ErrorText" TextWrapping="Wrap" Foreground="#A1343F"/>
            <DockPanel Margin="0,9,0,0">
                <Button DockPanel.Dock="Right" Name="Save" Width="94" Height="33" Content="保存目标" Background="#D9E9FF"/>
                <Button DockPanel.Dock="Right" Name="Cancel" Width="60" Height="33" Content="取消" IsCancel="True" Margin="0,0,8,0"/>
                <TextBlock FontSize="11.5" Foreground="#596F8D" VerticalAlignment="Center" TextWrapping="Wrap"
                           Text="回车新增一点 · Shift+回车换行"/>
            </DockPanel>
        </StackPanel>
        <ScrollViewer VerticalScrollBarVisibility="Auto">
            <StackPanel>
                <DockPanel Margin="0,8,0,4">
                    <Button Name="AddExpected" DockPanel.Dock="Right" Content="＋ 添加一点" FontSize="12"
                            Height="27" Background="#E9F2FF" AutomationProperties.Name="添加预期贡献"/>
                    <TextBlock Text="预期贡献" FontWeight="Bold" VerticalAlignment="Center"/>
                </DockPanel>
                <TextBlock FontSize="12" Foreground="#596F8D" Text="下次组会前，希望交付哪些结果？" Margin="0,0,0,8"/>
                <StackPanel Name="Expected"/>
                <DockPanel Margin="0,9,0,4">
                    <Button Name="AddActual" DockPanel.Dock="Right" Content="＋ 添加一点" FontSize="12"
                            Height="27" Background="#E9F2FF" AutomationProperties.Name="添加实际贡献"/>
                    <TextBlock Text="实际贡献" FontWeight="Bold" VerticalAlignment="Center"/>
                </DockPanel>
                <TextBlock Name="ActualHint" FontSize="12" Foreground="#596F8D" Text="可先留空，引用进展时会自动新增一点。" Margin="0,0,0,8"/>
                <StackPanel Name="Actual"/>
            </StackPanel>
        </ScrollViewer>
    </DockPanel>
</Window>
'@
    $dlg = [Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($markup))
    $dlg.Owner = $window
    $dlg.MaxHeight = [Windows.SystemParameters]::WorkArea.Height - 32
    $dlg.Title = if ($new) { '新建周期目标' } elseif ($Actual) { '编辑实际贡献' } else { '编辑周期目标' }
    $dlg.Tag = @{ cycle=$cycle; goal=$goal }
    $dlg.FindName('Range').Text = (Get-CycleDate $cycle.start).ToString('M月d日') + ' — ' + (Get-CycleDate $cycle.start 1).ToString('M月d日')
    $dlg.FindName('Main').IsChecked = $goal.kind -eq 'main'
    $dlg.FindName('Growth').IsChecked = $goal.kind -eq 'growth'
    $dlg.FindName('Main').IsEnabled = $dlg.FindName('Growth').IsEnabled = $new
    $dlg.FindName('NameBox').Text = $goal.title
    $dlg.Resources.Add([Windows.Controls.Button],$window.FindResource([Windows.Controls.Button]))
    $dlg.FindName('NameBox').IsReadOnly = $cycle.closed
    $future = $cycle.start -gt $script:cycleKey
    Initialize-PointEditors $dlg $goal 'Expected' '预期贡献' $cycle.closed
    Initialize-PointEditors $dlg $goal 'Actual' '实际贡献' $future
    if ($future) { $dlg.FindName('ActualHint').Text = '本周期开始后可填写实际贡献。' }
    $dlg.FindName('Save').Add_Click({
        param($sender,$e)
        $d = [Windows.Window]::GetWindow($sender)
        $edited = $d.Tag.goal.PSObject.Copy()
        $edited.title = $d.FindName('NameBox').Text.Trim()
        if (-not $edited.title) { $d.FindName('ErrorText').Text = '先写一下目标名称。'; return }
        $edited.kind = if ($d.FindName('Main').IsChecked) { 'main' } else { 'growth' }
        foreach ($field in 'Expected','Actual') {
            $panel = $d.FindName($field)
            if (-not $panel.Tag.Locked) { $edited.$field = @(Read-PointEditors $panel) }
        }
        try { Set-CycleGoal $d.Tag.cycle $edited }
        catch { $d.FindName('ErrorText').Text = "未保存。$($_.Exception.Message)"; return }
        $d.DialogResult = $true
    })
    if ($Actual -or $cycle.closed) {
        $first = $dlg.FindName('Actual').Children[0].FindName('Body')
        $first.Add_Loaded({ param($sender,$e) [void]$sender.Focus(); $sender.BringIntoView() })
    } else { [void]$dlg.FindName('NameBox').Focus() }
    if ($dlg.ShowDialog()) {
        $msg = '目标已保存'
        if ($Source) {
            $created = Get-CycleGoal (Get-WorkCycle $cycle.start) $goal.id
            $link = @{ id=$created.id; role=$created.kind }
            if ($Source.page) {
                $Source.page.InputGoal.Tag = $link
            } else {
                try {
                    Set-TaskGoal $Source.key $Source.items $link
                    Close-TaskSelection
                    $msg = "已创建目标并关联 $($Source.items.Count) 项"
                } catch { $msg = '目标已保存，但关联未保存，请重新关联' }
            }
        }
        Render-AllTasks
        Show-Notice $msg
    }
}

function Set-MeetingTime {
    $time = Show-InputDialog '组会时间' '周一和周四的切换时间（24 小时制，例如 09:30）' (Get-MeetingTime)
    if (-not $time) { return }
    if ($time -notmatch '^(?:[01]\d|2[0-3]):[0-5]\d$') { Show-Notice '请使用 09:30 这样的时间格式'; return }
    $old = Get-MeetingTime
    $global:notes['_meetingTime'] = $time
    $key = Get-CycleKey ([datetime]::Now)
    if (($key -lt $script:cycleKey) -and (Get-WorkCycle $key).closed) {
        $global:notes['_meetingTime'] = $old
        Show-Notice '该时间会重新打开已归档周期，请在组会后调整'
        return
    }
    try { Save-Notes }
    catch { $global:notes['_meetingTime'] = $old; Show-Notice '时间未保存，请重试'; return }
    Update-CycleClock -Force
    Render-AllTasks
}

function Open-CyclePage([string]$key = $script:cycleKey, [switch]$Report) {
    $script:viewCycle = $key
    $script:cycleReport = $Report.IsPresent
    $cycleTab.IsSelected = $true
    Render-CyclePage
    $window.FindName('CycleScroll').ScrollToTop()
}

function Hide-MeetingPane {
    if (-not $script:reportDocked) { return }
    $script:reportDocked = $false
    $window.FindName('ReportPane').Visibility = 'Collapsed'
    $taskTabs.Margin = '0'
    $window.MinWidth = $script:normalSize.Minimum
    if ($window.WindowState -eq 'Normal') {
        $window.Width = $script:normalSize.Width
        $window.Left = $script:normalSize.Left
    }
    Update-CycleHero
}

function Show-MeetingPane {
    if ($script:reportDocked) { Hide-MeetingPane; return }
    $work = [Windows.SystemParameters]::WorkArea
    if ($work.Width -lt 720 -or $window.WindowState -ne 'Normal') {
        Open-CyclePage -Report
        return
    }
    $script:normalSize = @{ Width=$window.Width; Left=$window.Left; Minimum=$window.MinWidth }
    $window.MinWidth = 680
    $window.Width = [math]::Min($work.Width - 20, $script:normalSize.Width + 338)
    if ($window.Left -ge $work.Left -and $window.Left -lt $work.Right) {
        $window.Left = [math]::Max($work.Left, [math]::Min($work.Right - $window.Width, $window.Left))
    }
    $script:reportDocked = $true
    $taskTabs.Margin = '0,0,338,0'
    $window.FindName('ReportPane').Visibility = 'Visible'
    Update-CycleViews
}

function Get-CycleHint {
    $cycle = Get-WorkCycle
    $mains = @(Get-MainGoals $cycle)
    if (-not $mains.Count) {
        if ($cycleTab.IsSelected) { return '林哥，先定下这次组会前的主线吧！' }
        return
    }
    $todo = ''
    foreach ($goal in $mains) {
        $stat = Get-GoalStats $cycle $goal
        $label = Get-RoleCaption $cycle $goal.id 'main'
        if ($stat.Today.Count) { return "林哥，今天先推进$label 的「$($stat.Today[0].title)」吧！" }
        if ($todo) { continue }
        if ($stat.Pending.Count) { $todo = "林哥，$label 还有待安排的步骤，挑一个排到今天吧。" }
        elseif (-not $stat.Total) { $todo = "林哥，把$label 拆成今天能完成的一步吧。" }
        elseif ($stat.Done -lt $stat.Total) { $todo = "林哥，看看$label 还有哪些步骤吧。" }
    }
    if ($todo) { return $todo }
    return '林哥，主线步骤完成啦，核对一下实际贡献吧！'
}

function New-ScheduleButton($entry) {
    $btn = New-CycleButton '＋ 排到今天' $entry {
        param($sender,$e)
        $r = $sender.Tag
        Invoke-TaskTransfer $r.key @($r.task) 'today' '排到今天'
    } '#DCEBFF'
    $btn.ToolTip = '移动原事项，保留子任务和进展'
    return $btn
}

function Add-MainSummary($panel, $cycle, $g, $compact, $multiple, $short) {
    $stat = Get-GoalStats $cycle $g
    $label = Get-RoleCaption $cycle $g.id 'main'
    $heading = [Windows.Controls.DockPanel]::new()
    $pick = New-CycleButton $label $g {
        param($sender,$e)
        $DailyPage.InputGoal.Tag = @{ id=$sender.Tag.id; role='main' }
        Update-GoalPicker $DailyPage
        [void]$DailyPage.InputBox.Focus()
        Show-Notice ('新事项将关联「' + $sender.Tag.title + '」')
    } '#DBEAFF'
    $pick.Padding = '6,2'
    $pick.MinHeight = 22
    $pick.FontSize = 11.5
    $pick.Margin = '0,0,6,0'
    $pick.ToolTip = '点此在下方添加「' + $g.title + '」的今日事项'
    [void]$heading.Children.Add($pick)
    $title = New-CycleText $g.title 14 '#1D2F4A' -Bold
    $title.TextWrapping = 'NoWrap'
    $title.TextTrimming = 'CharacterEllipsis'
    $title.ToolTip = $g.title
    $title.Margin = '0,0,6,0'
    [void]$heading.Children.Add($title)

    $meter = [Windows.Controls.StackPanel]::new()
    $meter.Orientation = 'Horizontal'
    $meter.VerticalAlignment = 'Center'
    $meter.ToolTip = "已完成 $($stat.Done) 步 · 今天做 $($stat.Today.Count) 步 · 待安排 $($stat.Pending.Count) 步"
    $bar = [Windows.Controls.ProgressBar]::new()
    $bar.Template = $DailyPage.Progress.Template
    $bar.Margin = '0,0,7,0'
    $bar.Maximum = [math]::Max($stat.Total,1)
    $bar.Value = $stat.Done
    $bar.Height = 5
    $bar.Width = 48
    $bar.VerticalAlignment = 'Center'
    if (($window.Width - $taskTabs.Margin.Right) -ge 390) { [void]$meter.Children.Add($bar) }
    [void]$meter.Children.Add((New-CycleText "$($stat.Done) / $($stat.Total) 步" 11.5 '#285FC0'))
    Add-CycleRow $panel $heading $meter '0,4,3,3'
    if ($compact) { return }

    $expected = Format-Contribution $g 'expected'
    if (-not $expected) { $expected = '在周期目标中填写预期贡献' }
    $summary = $expected -replace '\r\n?|\n','   '
    $info = New-CycleText "预期  $summary" 12
    $info.ToolTip = $expected
    $info.TextTrimming = 'CharacterEllipsis'
    $info.Margin = '1,0,3,2'
    if ($multiple) { $info.TextWrapping = 'NoWrap' }
    else { $info.MaxHeight = 38 }
    if (-not $short -or ($stat.Total -gt 0 -and -not $stat.Pending.Count)) {
        [void]$panel.Children.Add($info)
    } else { $title.ToolTip = $g.title + [Environment]::NewLine + $expected }
    if ($stat.Pending.Count) {
        $next = $stat.Pending[0]
        $hint = New-CycleText ('待安排 · ' + $next.title) 12
        $hint.TextWrapping = 'NoWrap'
        $hint.TextTrimming = 'CharacterEllipsis'
        $hint.ToolTip = $next.title
        Add-CycleRow $panel $hint (New-ScheduleButton $next) '0,1,3,1'
    } elseif (-not $stat.Total) {
        $link = New-CycleButton '＋ 添加步骤' $g { param($sender,$e) Add-GoalStep $sender.Tag } '#DBEAFF'
        Add-CycleRow $panel (New-CycleText '还没有主线步骤' 12) $link '0,1,3,1'
    }
}

function Update-CycleHero {
    $offset = 0
    if ($DailyPage.Hero.Content) { $offset = $DailyPage.Hero.Content.Tag.VerticalOffset }
    $DailyPage.Hero.Content = $null
    $height = if ($window.ActualHeight) { $window.ActualHeight } else { $window.Height }
    if ($height -lt 440 -or $script:currentDate -ne $script:calendarDay -or -not $script:cycleKey) { return }
    $cycle = Get-WorkCycle
    $mains = @(Get-MainGoals $cycle)
    $end = Get-CycleDate $cycle.start 1
    $days = ($end - [datetime]::Today).Days
    $when = if ($days -eq 0) { '今天组会' } elseif ($days -eq 1) { '明天组会' } else { "距组会 $days 天" }
    $range = (Get-CycleDate $cycle.start).ToString('M/d') + ' — ' + $end.ToString('M/d')
    $root = [Windows.Controls.StackPanel]::new()
    $DailyPage.Hero.Content = $root
    $body = New-CycleCard $root '#EDF4FF'
    if (-not $mains.Count) {
        $new = New-CycleButton '＋ 定主线' $null { Edit-CycleGoal (Get-WorkCycle) $null } '#D9E9FF'
        $left = New-CycleButton "本期目标 · $range  ›" $null { Open-CyclePage }
        $left.Padding = '0'
        $left.HorizontalAlignment = 'Left'
        $left.ToolTip = '打开周期目标，安排主线和个人成长'
        Add-CycleRow $body $left $new '0'
        return
    }
    $top = New-CycleButton "本期主线 · $range  ›" $null { Open-CyclePage }
    $top.Padding = '0'
    $top.HorizontalAlignment = 'Left'
    $top.FontWeight = 'Bold'
    $top.ToolTip = '打开周期目标 · ' + (Format-CycleDate $end) + ' ' + (Get-MeetingTime) + ' 组会'
    $right = [Windows.Controls.StackPanel]::new()
    $right.Orientation = 'Horizontal'
    if (($window.Width - $taskTabs.Margin.Right) -ge 424) {
        $deadline = New-CycleText $when 11.5 '#925518'
        $deadline.Margin = '0,0,4,0'
        $deadline.ToolTip = (Format-CycleDate $end) + ' ' + (Get-MeetingTime)
        [void]$right.Children.Add($deadline)
    }
    $new = New-CycleButton '＋' $null { Edit-CycleGoal (Get-WorkCycle) $null }
    $new.FontSize = 15
    $new.Padding = '4,0'
    $new.ToolTip = '新增周期目标'
    [Windows.Automation.AutomationProperties]::SetName($new,'新增周期目标')
    [void]$right.Children.Add($new)
    $meeting = New-CycleButton '晨会稿' $null { Show-MeetingPane } '#DBEAFF'
    $meeting.ToolTip = '查看预期贡献，引用进展，整理实际贡献'
    [void]$right.Children.Add($meeting)
    if ($height -ge 558) {
        $glyph = if ($script:cycleFolded) { '﹀' } else { '︿' }
        $fold = New-CycleButton $glyph $null { $script:cycleFolded = -not $script:cycleFolded; Update-CycleHero }
        $fold.ToolTip = if ($script:cycleFolded) { '展开主线明细' } else { '只显示标题和进度' }
        [void]$right.Children.Add($fold)
    }
    Add-CycleRow $body $top $right '0,0,0,2'

    # Keep room for today's list and its input even with many simultaneous goals.
    $scroll = [Windows.Controls.ScrollViewer]::new()
    $scroll.VerticalScrollBarVisibility = 'Auto'
    $scroll.HorizontalScrollBarVisibility = 'Disabled'
    $scroll.MaxHeight = [math]::Max(38.0,[math]::Min(330.0,($height - 360) * .60))
    $scroll.Content = [Windows.Controls.StackPanel]::new()
    $root.Tag = $scroll
    [void]$body.Children.Add($scroll)
    $compact = $script:cycleFolded -or $height -lt 558
    foreach ($g in $mains) {
        if ($scroll.Content.Children.Count) {
            $divider = [Windows.Controls.Border]::new()
            $divider.Height = 1
            $divider.Background = '#D9E6FA'
            $divider.Margin = '0,3,4,1'
            [void]$scroll.Content.Children.Add($divider)
        }
        Add-MainSummary $scroll.Content $cycle $g $compact ($mains.Count -gt 1) ($height -lt 650 -and $mains.Count -gt 1)
    }
    if ($offset -gt 0) { $scroll.ScrollToVerticalOffset($offset) }
}

function Add-GoalStep($goal) {
    $title = Show-InputDialog '添加待安排步骤' ('目标 · ' + $goal.title)
    if (-not $title) { return }
    try { Add-LinkedTask $TodoKey $title @{ id=$goal.id; role=$goal.kind } }
    catch { Show-Notice "未能添加步骤。$($_.Exception.Message)"; return }
    Render-AllTasks
    Show-Notice '已添加到 To Do，可排到今天'
}

function Add-GoalCard($panel, $cycle, $goal) {
    $stat = Get-GoalStats $cycle $goal
    $kind = $goal.kind
    $card = New-CycleCard $panel
    $tag = @{ cycle=$cycle; goal=$goal }
    $label = Get-RoleCaption $cycle $goal.id $kind
    $focused = (Get-FocusGoal $cycle).id -eq $goal.id
    if ($focused) { $label += ' · 置顶' }
    $head = New-CycleText "$label   $($goal.title)" 14 $script:cycleColors[$kind][0] -Bold
    $edit = New-CycleButton '编辑' $tag { param($b,$e) Edit-CycleGoal $b.Tag.cycle $b.Tag.goal }
    Add-CycleRow $card $head $edit
    foreach ($field in 'expected','actual') {
        $name = if ($field -eq 'expected') { '预期贡献' } else { '实际贡献' }
        $value = Format-Contribution $goal $field
        if (-not $value) { $value = '待填写' }
        $caption = New-CycleText $name 12 '#425D80' -Bold
        $caption.Margin = '0,4,0,2'
        [void]$card.Children.Add($caption)
        $line = New-CycleText $value 12.5
        $line.Margin = '0,0,0,4'
        [void]$card.Children.Add($line)
    }
    $progress = "$($script:cycleLabels[$kind])步骤 $($stat.Done) / $($stat.Total)"
    if ($cycle.start -eq $script:cycleKey) { $progress += "    今天做 $($stat.Today.Count)    待安排 $($stat.Pending.Count)" }
    $summary = New-CycleText $progress 12 '#285FC0'
    $summary.Margin = '0,6,0,4'
    [void]$card.Children.Add($summary)
    foreach ($row in $stat.Rows) {
        $role = if ($row.role -eq 'support') { '支撑 · ' } else { '' }
        $item = New-CycleText ($role + $row.title) 13 '#1D2F4A'
        if ($row.done) { $status = New-CycleText '已完成' 12 '#237557' }
        elseif ($cycle.closed) { $status = New-CycleText '未完成' 12 '#925518' }
        elseif ($row.key -in $TodoKey,$OngoingKey -and $cycle.start -eq $script:cycleKey) {
            $status = New-ScheduleButton $row
        } elseif ($row.key -eq $script:calendarDay) {
            $status = New-CycleButton '今日事项  ›' $null { Open-Today }
        } elseif ($row.key -eq $TodoKey) { $status = New-CycleText '待安排' 12 }
        elseif ($row.key -eq $OngoingKey) { $status = New-CycleText '持续任务' 12 }
        else { $status = New-CycleText $row.key 12 }
        Add-CycleRow $card $item $status
    }
    if ($cycle.closed) { return }
    $tools = [Windows.Controls.WrapPanel]::new()
    $tools.Margin = '0,6,0,0'
    [void]$tools.Children.Add((New-CycleButton '＋ 新增步骤' $goal {
        param($b,$e) Add-GoalStep $b.Tag
    } '#DFEBFF'))
    if ($kind -eq 'main' -and -not $focused) {
        [void]$tools.Children.Add((New-CycleButton '置顶主线' $tag {
            param($b,$e)
            $next = $b.Tag.cycle.PSObject.Copy()
            $next.focus = $b.Tag.goal.id
            try { Set-WorkCycle $next } catch { Show-Notice '置顶未保存，请重试'; return }
            $DailyPage.InputGoal.Tag = $null
            $DailyPage.Hero.Content = $null
            Update-CycleViews
        }))
    }
    $remove = New-CycleButton '移除目标' $tag {
        param($b,$e)
        $v = $b.Tag
        $msg = '移除「' + $v.goal.title + '」和该目标的预期、实际贡献？原事项和全部进展都会保留。'
        if ([Windows.MessageBox]::Show($window,$msg,'移除目标','YesNo','Question','No') -ne 'Yes') { return }
        try { Remove-CycleGoal $v.cycle $v.goal } catch { Show-Notice '移除未保存，请重试'; return }
        Render-AllTasks
    }
    $remove.Foreground = '#657B99'
    [void]$tools.Children.Add($remove)
    [void]$card.Children.Add($tools)
}

# 引用是显式操作。仅复制所选原文，之后实际贡献可以独立改写。
$onQuoteProgress = {
    param($sender,$e)
    $v = $sender.Tag
    $cycle = Get-WorkCycle $v.start
    $g = Get-CycleGoal $cycle $v.id
    if (-not $g) { Show-Notice '请先重新关联目标'; return }
    try { $added = Add-GoalQuote $cycle $g $v.text }
    catch { Show-Notice '引用没有保存，请重试'; return }
    if (-not $added) { Show-Notice '这条进展已在实际贡献中'; return }
    Render-AllTasks
    Show-Notice '已写入实际贡献，可以在晨会稿中改写'
}

function Add-ProgressQuote($panel, $task, $update, $control, [switch]$Preview) {
    if (-not $task.goalId) { return }
    $g = Get-CycleGoal (Get-WorkCycle) $task.goalId
    if (-not $g) { return }
    $tag = @{ start=$script:cycleKey; id=$g.id; text=$update.text }
    Add-TaskMenuAction $control.ContextMenu '引用到实际贡献' $tag $onQuoteProgress
    $quoted = Test-QuotedProgress $g $update.text
    $label = if ($quoted) { '已引用' } elseif ($Preview) { '引用' } else { '引用到实际贡献' }
    $quote = New-CycleButton $label $tag $onQuoteProgress
    $quote.IsEnabled = -not $quoted
    $quote.ToolTip = '引用到「' + $g.title + '」的实际贡献'
    $quote.Padding = '4,0'
    $quote.FontSize = 11.5
    $quote.MinHeight = 20
    $quote.VerticalAlignment = 'Top'
    if ($Preview) {
        [Windows.Controls.DockPanel]::SetDock($quote,'Right')
        $panel.Children.Insert(0,$quote)
    } else {
        $quote.HorizontalAlignment = 'Left'
        [void]$panel.Children.Add($quote)
    }
}

function Render-MeetingReport($panel, $cycle) {
    $panel.Children.Clear()
    $draft = Get-MeetingDraft $cycle
    $copy = New-CycleButton '复制晨会稿' $draft {
        param($b,$e)
        try { [Windows.Clipboard]::SetText($b.Tag); Show-Notice '晨会稿已复制' }
        catch { Show-Notice '剪贴板暂时不可用，可选中全文复制' }
    } '#DCEBFF'
    $copy.IsEnabled = [bool]$draft
    $preview = [Windows.Controls.Expander]::new()
    $preview.Header = '预览全文'
    $preview.FontSize = 12.5
    $preview.IsEnabled = [bool]$draft
    $preview.Foreground = '#285FC0'
    $preview.VerticalAlignment = 'Top'
    $preview.Content = New-UpdateHistoryText ([string]$draft)
    Add-CycleRow $panel $preview $copy
    if (@($cycle.goals | Where-Object { $_.kind -eq 'growth' }).Count) {
        $include = [Windows.Controls.CheckBox]::new()
        $include.Content = '将个人成长写入晨会稿'
        $include.IsChecked = $cycle.includeGrowth
        $include.FontSize = 12.5
        $include.Margin = '0,2,0,8'
        $include.Tag = $cycle
        $include.Add_Click({
            param($b,$e)
            $next = $b.Tag.PSObject.Copy()
            $next.includeGrowth = [bool]$b.IsChecked
            try { Set-WorkCycle $next } catch { $b.IsChecked = -not $next.includeGrowth; Show-Notice '选择未保存'; return }
            Update-CycleViews
        })
        [void]$panel.Children.Add($include)
    }
    if (-not $draft) {
        $empty = New-CycleText '填写实际贡献或引用进展后，即可复制晨会稿。' 12
        $empty.Margin = '0,3,0,8'
        [void]$panel.Children.Add($empty)
    }
    foreach ($g in $cycle.goals) {
        if ($g.kind -eq 'growth' -and -not $cycle.includeGrowth) { continue }
        $fill = if ($panel -eq $window.FindName('ReportList')) { 'White' } else { '#F3F7FD' }
        $card = New-CycleCard $panel $fill
        $title = if ($g.kind -eq 'growth') { '个人成长 · ' + $g.title } else { $g.title }
        [void]$card.Children.Add((New-CycleText $title 14 '#1D2F4A' -Bold))
        $expect = Format-Contribution $g 'expected'
        if (-not $expect) { $expect = '待填写' }
        $note = New-CycleText ('预期贡献' + [Environment]::NewLine + $expect) 12
        $note.Margin = '0,7,0,0'
        [void]$card.Children.Add($note)
        $edit = New-CycleButton '编辑' @{cycle=$cycle;goal=$g} {
            param($b,$e) Edit-CycleGoal $b.Tag.cycle $b.Tag.goal -Actual
        } '#E6F0FF'
        Add-CycleRow $card (New-CycleText '实际贡献' 12.5 '#285FC0' -Bold) $edit '0,9,0,2'
        $text = Format-Contribution $g 'actual'
        if (-not $text) { $text = '还没有记录' }
        $actual = New-UpdateHistoryText $text
        $actual.FontSize = 13
        $actual.Foreground = '#1D2F4A'
        [void]$card.Children.Add($actual)
        $quotes = @(foreach ($r in (Get-GoalRows $cycle $g -WithProgress)) {
            foreach ($q in $r.quotes) { if ($q.text -and -not (Test-QuotedProgress $g $q.text)) { $q } }
        })
        if ($quotes.Count) {
            $hint = New-CycleText '本期可引用的进展' 12 '#596F8D' -Bold
            $hint.Margin = '0,12,0,1'
            [void]$card.Children.Add($hint)
            foreach ($q in ($quotes | Sort-Object at -Descending)) {
                $stamp = (Format-UpdateTimestamp $q.at) + ' · ' + $q.source
                $meta = New-CycleText $stamp 11.5
                $meta.ToolTip = $stamp
                $meta.TextWrapping = 'NoWrap'
                $meta.TextTrimming = 'CharacterEllipsis'
                $tag = @{ start=$cycle.start; id=$g.id; text=$q.text }
                Add-CycleRow $card $meta (New-CycleButton '引用' $tag $onQuoteProgress) '0,5,0,0'
                [void]$card.Children.Add((New-CycleText $q.text 12.5 '#1D2F4A'))
            }
        }
    }
}

function Render-CyclePage {
    if (-not $script:viewCycle) { return }
    $key = $script:viewCycle
    $cycle = Get-WorkCycle $key
    $start = Get-CycleDate $key
    $end = Get-CycleDate $key 1
    $status = if ($key -eq $script:cycleKey) { '本周期' } elseif ($key -lt $script:cycleKey) { '历史周期' } else { '计划周期' }
    $days = if ($start.DayOfWeek -eq 'Monday') { '周一会后 → 周四会前' } else { '周四会后 → 周一会前' }
    $window.FindName('PeriodName').Text = "$status · $days"
    $window.FindName('PeriodRange').Text = $start.ToString('yyyy年M月d日') + ' — ' + $end.ToString('M月d日')
    $list = $window.FindName('GoalList')
    $list.Children.Clear()
    $actions = $window.FindName('CycleActions')
    $actions.Children.Clear()
    if ($key -gt $script:cycleKey) { $script:cycleReport = $false }
    if (-not $script:cycleReport -and $key -ge $script:cycleKey) {
        [void]$actions.Children.Add((New-CycleButton '＋ 新增目标' $cycle {
            param($b,$e) Edit-CycleGoal $b.Tag $null
        } '#DEEBFF'))
    }
    if ($key -le $script:cycleKey) {
        $toggle = if ($script:cycleReport) { '‹ 目标列表' } else { '晨会稿  ›' }
        [void]$actions.Children.Add((New-CycleButton $toggle $null {
            $script:cycleReport = -not $script:cycleReport
            Render-CyclePage
            $window.FindName('CycleScroll').ScrollToTop()
        } '#EAF2FF'))
    }
    $time = New-CycleButton ("组会 " + (Get-MeetingTime)) $null { Set-MeetingTime }
    $time.ToolTip = '修改每周一、周四的周期切换时间'
    [void]$actions.Children.Add($time)
    [void]$actions.Children.Add((New-CycleButton '回今天' $null { Open-Today }))
    if (-not $cycle.goals.Count) {
        $card = New-CycleCard $list
        if ($key -lt $script:cycleKey) {
            [void]$card.Children.Add((New-CycleText '这个周期没有记录目标。'))
        } else {
            [void]$card.Children.Add((New-CycleText '下次组会，你想交付什么？' 15 '#1D2F4A' -Bold))
            $tip = New-CycleText '先写一条主线，再把步骤排到今天。个人练习可以单独设为成长目标。'
            $tip.Margin = '0,6,0,8'
            [void]$card.Children.Add($tip)
            [void]$card.Children.Add((New-CycleButton '新建第一个目标' $cycle {
                param($b,$e) Edit-CycleGoal $b.Tag $null
            } '#DCEBFF'))
        }
    } elseif ($script:cycleReport) {
        Render-MeetingReport $list $cycle
    } else {
        foreach ($goal in $cycle.goals) { Add-GoalCard $list $cycle $goal }
    }
}

function Update-CycleViews {
    if (-not $script:cycleKey) { return }
    if ($script:currentDate -ne $script:calendarDay) { Hide-MeetingPane }
    foreach ($p in @($DailyPage,$TodoPage,$OngoingPage)) { Update-GoalPicker $p }
    Update-CycleHero
    if ($cycleTab.IsSelected) { Render-CyclePage }
    if ($script:reportDocked) {
        $window.FindName('ReportTitle').Text = (Format-CycleDate (Get-CycleDate $script:cycleKey 1)) + ' · 晨会稿'
        Render-MeetingReport $window.FindName('ReportList') (Get-WorkCycle)
    }
}

function Update-CycleClock([switch]$Force) {
    $now = [datetime]::Now
    $minute = $now.ToString('yyyy-MM-dd HH:mm')
    if (-not $Force -and $script:clockMinute -eq $minute) { return }
    $script:clockMinute = $minute
    if ($script:cycleKey -eq (Get-CycleKey $now)) { return }
    if (-not (Save-TaskTitle $script:activeTitle)) { return }
    try { [void](Sync-WorkCycle $now) }
    catch { Show-Notice '周期未能归档，一分钟后重试'; return }
    Close-TaskSelection
    $script:cycleReport = $false
    Render-AllTasks
}

function Initialize-CycleViews {
    $script:cycleTab = $window.FindName('CycleTab')
    $window.Add_SizeChanged({
        param($sender,$e)
        if ($e.HeightChanged -or $e.WidthChanged) { Update-CycleHero }
    })
    $window.FindName('PrevPeriod').Tag = -1
    $window.FindName('NextPeriod').Tag = 1
    foreach ($name in 'PrevPeriod','NextPeriod') {
        $window.FindName($name).Add_Click({
            param($b,$e)
            $script:viewCycle = (Get-CycleDate $script:viewCycle $b.Tag).ToString('yyyy-MM-dd')
            Render-CyclePage
            $window.FindName('CycleScroll').ScrollToTop()
        })
    }
    $window.FindName('ThisPeriod').Add_Click({ Open-CyclePage })
    $window.FindName('HideReport').Add_Click({ Hide-MeetingPane })
    $taskTabs.Add_SelectionChanged({
        param($sender,$e)
        if ($sender -ne $e.OriginalSource) { return }
        if ($sender.SelectedIndex -ne 0) { Hide-MeetingPane }
        if ($cycleTab.IsSelected) { Render-CyclePage }
    })
    foreach ($page in @($DailyPage,$TodoPage,$OngoingPage)) {
        $page.InputGoal.DataContext = $page
        $page.InputGoal.Add_Click({
            param($b,$e)
            Open-LinkMenu $b $null @() $b.DataContext
        })
    }
}
