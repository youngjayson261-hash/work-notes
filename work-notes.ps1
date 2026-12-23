Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$dataFile = Join-Path $scriptDir 'work-notes-data.json'
# A second launch (including the reminder) returns the existing window to today.
$instanceName = 'Local\WorkNotesToday-' + [Convert]::ToBase64String(
    [Text.Encoding]::UTF8.GetBytes($scriptDir.ToLowerInvariant())).Replace('/', '_')
$firstInstance = $false
$showToday = [Threading.EventWaitHandle]::new($false, 'AutoReset', $instanceName, [ref]$firstInstance)
if (-not $firstInstance) {
    [void]$showToday.Set()
    $showToday.Dispose()
    return
}

$TodoKey = '_todo'
$OngoingKey = '_ongoing'
$script:hideDailyDone = $false

# ================= 数据读写 =================
function Copy-Updates($source) {
    $updates = New-Object System.Collections.ArrayList
    foreach ($u in $source.updates) {
        [void]$updates.Add([pscustomobject]@{ at = [string]$u.at; text = [string]$u.text })
    }
    Write-Output -NoEnumerate $updates
}

$global:notes = @{}
if (Test-Path $dataFile) {
    try {
        $raw = Get-Content -LiteralPath $dataFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        foreach ($p in $raw.PSObject.Properties) {
            if ($p.Name -in '_files','_fileDomains') {
                $global:notes[$p.Name] = @($p.Value)
                continue
            }
            if ($p.Name -eq '_carryDate') {
                $global:notes[$p.Name] = [string]$p.Value
                continue
            }
            $list = New-Object System.Collections.ArrayList
            foreach ($item in @($p.Value)) {
                $subs = New-Object System.Collections.ArrayList
                if ($null -ne $item.subs) {
                    foreach ($s in @($item.subs)) {
                        [void]$subs.Add([pscustomobject]@{ text = [string]$s.text; done = [bool]$s.done; updates = Copy-Updates $s })
                    }
                }
                [void]$list.Add([pscustomobject]@{
                    text    = [string]$item.text
                    done    = [bool]$item.done
                    created = [string]$item.created
                    carry   = $item.carry
                    subs    = $subs
                    updates = Copy-Updates $item
                })
            }
            $global:notes[$p.Name] = $list
        }
    } catch {
        $showToday.Dispose()
        [void][Windows.MessageBox]::Show("无法读取便签，已停止加载以保护原文件。请检查 $dataFile", '工作便签')
        return
    }
}

function Save-Notes([hashtable]$Data = $global:notes) {
    $json = ConvertTo-Json -InputObject $Data -Depth 12
    $tempFile = "$dataFile.tmp"
    [IO.File]::WriteAllText($tempFile, $json, [Text.UTF8Encoding]::new($false))
    if ([IO.File]::Exists($dataFile)) {
        [IO.File]::Replace($tempFile, $dataFile, "$dataFile.bak")
    } else {
        [IO.File]::Move($tempFile, $dataFile)
    }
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
        carry   = $null
        subs    = (New-Object System.Collections.ArrayList)
        updates = (New-Object System.Collections.ArrayList)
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

# ================= 每日顺延 =================
function Copy-DailyTask($task, [switch]$KeepSubtaskState) {
    $copy = New-TaskObj $task.text ''
    $copy.updates = Copy-Updates $task
    foreach ($sub in $task.subs) {
        [void]$copy.subs.Add([pscustomobject]@{
            text    = $sub.text
            done    = $KeepSubtaskState.IsPresent -and [bool]$sub.done
            updates = Copy-Updates $sub
        })
    }
    return $copy
}

function Move-UpdateDraft($source, $target) {
    if ($script:updateDrafts.ContainsKey($source)) {
        $script:updateDrafts[$target] = $script:updateDrafts[$source]
        $script:updateDrafts.Remove($source)
    }
    if ($script:editingItem -eq $source) { $script:editingItem = $target }
}

function Get-CarryCount($info) {
    if (-not $info) { return 0 }
    if ($null -ne $info.times) { return [int]$info.times }
    # Records from before To Do always carried on consecutive days.
    $origin = [datetime]::ParseExact($info.origin, 'yyyy-MM-dd', $null)
    $from = [datetime]::ParseExact($info.from, 'yyyy-MM-dd', $null)
    return ($from - $origin).Days + 1
}

function Invoke-DailyCarry([string]$today) {
    $last = $global:notes['_carryDate']
    if ($last -and $last -ge $today) { return }
    $end = [datetime]::ParseExact($today, 'yyyy-MM-dd', $null)
    # On first use, bring in yesterday only. Subsequent starts fill in missed days.
    $date = if ($last) { [datetime]::ParseExact($last, 'yyyy-MM-dd', $null) } else { $end.AddDays(-1) }

    # Stage both sides of each transfer and its checkpoint in one atomic save.
    $pending = $global:notes.Clone()
    $moves = [System.Collections.ArrayList]::new()
    while ($date -lt $end) {
        $from = $date.ToString('yyyy-MM-dd')
        $date = $date.AddDays(1)
        $to = $date.ToString('yyyy-MM-dd')
        if (-not $pending.ContainsKey($from)) { continue }

        $source = $pending[$from].Clone()
        $pending[$from] = $source
        $target = $null
        for ($i = 0; $i -lt $source.Count; $i++) {
            $item = $source[$i]
            if ($item.carry.to -or (Test-TaskFullyDone $item)) { continue }
            if ($null -eq $target) {
                $target = [System.Collections.ArrayList]::new()
                if ($pending.ContainsKey($to)) { $target.AddRange($pending[$to]) }
                $pending[$to] = $target
            }

            $origin = if ($item.carry.origin) { $item.carry.origin } else { $from }
            $past = $item.PSObject.Copy()
            $past.done = $false
            $past.carry = [pscustomobject]@{ origin = $origin; from = [string]$item.carry.from; to = $to }
            $source[$i] = $past

            $copy = Copy-DailyTask $item -KeepSubtaskState
            $copy.carry = [pscustomobject]@{
                origin = $origin; from = $from; to = ''; times = (Get-CarryCount $item.carry) + 1
            }
            [void]$target.Add($copy)
            [void]$moves.Add(@{ Source = $item; Target = $copy })
        }
    }

    $pending['_carryDate'] = $today
    if ($global:notes.Count -gt 0) { Save-Notes -Data $pending }
    $global:notes = $pending
    foreach ($move in $moves) {
        Move-UpdateDraft $move.Source $move.Target
        for ($i = 0; $i -lt $move.Source.subs.Count; $i++) {
            Move-UpdateDraft $move.Source.subs[$i] $move.Target.subs[$i]
        }
    }
}

function Get-CarryLabel($task, [string]$day, [string]$today) {
    $info = $task.carry
    if (-not $info) { return '' }
    $start = [datetime]::ParseExact($info.origin, 'yyyy-MM-dd', $null)
    $date = [datetime]::ParseExact($day, 'yyyy-MM-dd', $null)
    $origin = if ($start.Year -eq $date.Year) { $start.ToString('M月d日') } else { $start.ToString('yyyy年M月d日') }
    if ($info.to) {
        $next = $date.AddDays(1).ToString('M月d日')
        $label = "当日未完成 · 已转至 $next"
        if ($info.origin -ne $day) { $label += " · 始于 $origin" }
        return $label
    }
    $source = ''
    if ($info.from) {
        $source = if ($day -eq $today) { '昨日转入 · ' } else { '前一日转入 · ' }
    }
    return "$($source)始于 $origin · 已顺延 $(Get-CarryCount $info) 次"
}

$script:currentDate = Get-Date -Format 'yyyy-MM-dd'

# ================= 界面 =================
[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="工作便签" Width="420" Height="580" Topmost="True"
        WindowStartupLocation="Manual" ResizeMode="CanResizeWithGrip"
        Background="#FFF8DC" FontFamily="Microsoft YaHei" FontSize="13">
    <Window.Resources>
        <Style x:Key="TaskTitle" TargetType="TextBox">
            <Setter Property="AutomationProperties.AutomationId" Value="TaskTitle"/>
            <Setter Property="AutomationProperties.Name" Value="编辑任务标题"/>
            <Setter Property="ToolTip" Value="单击修改标题，Enter 保存，Esc 取消"/>
            <Setter Property="TextWrapping" Value="Wrap"/>
            <Setter Property="MinHeight" Value="23"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="BorderBrush" Value="Transparent"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="0"/>
            <Style.Triggers>
                <DataTrigger Binding="{Binding IsChecked}" Value="True">
                    <Setter Property="TextDecorations" Value="Strikethrough"/>
                    <Setter Property="Foreground" Value="#A89B5F"/>
                </DataTrigger>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#F5F8FF"/>
                </Trigger>
                <Trigger Property="IsKeyboardFocused" Value="True">
                    <Setter Property="Background" Value="#F5F8FF"/>
                    <Setter Property="BorderBrush" Value="#7493D3"/>
                    <Setter Property="TextDecorations" Value="{x:Null}"/>
                    <Setter Property="Foreground" Value="#262A30"/>
                </Trigger>
            </Style.Triggers>
        </Style>
        <ControlTemplate x:Key="UpdateBubble" TargetType="Button">
            <Border x:Name="Surface" Background="Transparent" BorderBrush="Transparent"
                    BorderThickness="1" CornerRadius="8" Padding="5,2">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <Viewbox Width="17" Height="17">
                        <Canvas Width="24" Height="24">
                            <Path Stroke="{TemplateBinding Foreground}" StrokeThickness="1.75"
                                  StrokeLineJoin="Round" StrokeStartLineCap="Round" StrokeEndLineCap="Round"
                                  Data="M9,4 H15 C19,4 21,6.2 21,9.7 V12.5 C21,16 19,18 15.2,18 H11
                                        L5.6,21 L6.2,17.1 C4,16.3 3,14.6 3,12.5 V9.7 C3,6.1 5,4 9,4 Z
                                        M8,9 H16 M8,13 H13"/>
                        </Canvas>
                    </Viewbox>
                    <ContentPresenter x:Name="Count" VerticalAlignment="Center"/>
                </StackPanel>
            </Border>
            <ControlTemplate.Triggers>
                <Trigger Property="HasContent" Value="False">
                    <Setter Property="Foreground" Value="#625E55"/>
                </Trigger>
                <Trigger Property="HasContent" Value="True">
                    <Setter TargetName="Count" Property="Margin" Value="4,0,0,0"/>
                    <Setter TargetName="Surface" Property="Background" Value="#F0F4FF"/>
                    <Setter Property="Foreground" Value="#405FA2"/>
                </Trigger>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter TargetName="Surface" Property="BorderBrush" Value="#405FA2"/>
                    <Setter Property="Foreground" Value="#405FA2"/>
                </Trigger>
                <Trigger Property="IsKeyboardFocused" Value="True">
                    <Setter TargetName="Surface" Property="BorderBrush" Value="#405FA2"/>
                </Trigger>
                <Trigger Property="IsPressed" Value="True">
                    <Setter TargetName="Surface" Property="Background" Value="#DFE8FF"/>
                </Trigger>
            </ControlTemplate.Triggers>
        </ControlTemplate>
        <DataTemplate x:Key="UpdatePreview">
            <DockPanel MinHeight="20" TextElement.FontWeight="Normal">
                <Button x:Name="Stamp" Cursor="Hand" VerticalAlignment="Top" Height="20">
                    <Button.Template>
                        <ControlTemplate TargetType="Button">
                            <StackPanel Background="Transparent" Orientation="Horizontal">
                                <Border Width="2" Height="14" Background="#A9B9D9" CornerRadius="1"/>
                                <TextBlock Text="{TemplateBinding Content}" Margin="7,0" FontSize="11.5"
                                           Foreground="#766F63" VerticalAlignment="Center"/>
                            </StackPanel>
                        </ControlTemplate>
                    </Button.Template>
                </Button>
                <TextBox x:Name="Summary" IsReadOnly="True" IsReadOnlyCaretVisible="True" Cursor="IBeam"
                         TextWrapping="Wrap" FontSize="13" Foreground="#625E55" Background="Transparent"
                         AutomationProperties.Name="最新进展，可选择复制">
                    <TextBox.Template>
                        <ControlTemplate TargetType="TextBox">
                            <Grid Background="Transparent">
                                <TextBlock x:Name="Compact" Text="{TemplateBinding Tag}" IsHitTestVisible="False"
                                           Visibility="Collapsed" TextTrimming="CharacterEllipsis" VerticalAlignment="Center"/>
                                <ScrollViewer x:Name="PART_ContentHost" VerticalAlignment="Center"/>
                            </Grid>
                            <ControlTemplate.Triggers>
                                <!-- Keep the real text surface under the pointer, even in the one-line view. -->
                                <Trigger Property="IsSelectionActive" Value="False">
                                    <Setter TargetName="Compact" Property="Visibility" Value="Visible"/>
                                    <Setter TargetName="PART_ContentHost" Property="MaxHeight" Value="20"/>
                                    <Setter TargetName="PART_ContentHost" Property="Opacity" Value="0"/>
                                </Trigger>
                            </ControlTemplate.Triggers>
                        </ControlTemplate>
                    </TextBox.Template>
                </TextBox>
            </DockPanel>
        </DataTemplate>
        <DataTemplate x:Key="BatchView">
            <Grid Margin="0,10,0,0">
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>
                <DockPanel Margin="0,0,0,8">
                    <Button x:Name="SelectAll" Width="54" Height="28" Content="全选"
                            Background="#FFE9A8" BorderBrush="#D9C97A" ToolTip="只选择当前显示的可移动任务"/>
                    <Button x:Name="Cancel" Width="54" DockPanel.Dock="Right" Content="取消"
                            Background="#FFF8DC" BorderBrush="#D9C97A" ToolTip="退出多选 (Esc)"/>
                    <TextBlock x:Name="SelectionCount" Foreground="#405FA2" TextAlignment="Center"
                               TextWrapping="Wrap" VerticalAlignment="Center"/>
                </DockPanel>
                <Border Grid.Row="1" Background="White" BorderBrush="#E0D9B0" BorderThickness="1"
                        CornerRadius="6" Padding="5">
                    <ListBox x:Name="Rows" BorderThickness="0" SelectionMode="Multiple"
                             ScrollViewer.HorizontalScrollBarVisibility="Disabled"
                             AutomationProperties.Name="选择要移动的任务">
                        <ListBox.ItemContainerStyle>
                            <Style TargetType="ListBoxItem">
                                <Setter Property="Template">
                                    <Setter.Value>
                                        <ControlTemplate TargetType="ListBoxItem">
                                            <Border x:Name="Row" Padding="9,8" Margin="0,1" CornerRadius="6"
                                                    Background="Transparent" BorderThickness="1" BorderBrush="Transparent">
                                                <DockPanel>
                                                    <Grid Width="17" Height="17" Margin="0,2,9,0" VerticalAlignment="Top">
                                                        <Ellipse x:Name="Circle" Stroke="#B5B3A9" StrokeThickness="1.3"/>
                                                        <Path x:Name="Tick" Visibility="Hidden" Stroke="White" StrokeThickness="1.8"
                                                              StrokeLineJoin="Round" Data="M4,8 L7.3,11.3 L13,5.8"/>
                                                    </Grid>
                                                    <ContentPresenter/>
                                                </DockPanel>
                                            </Border>
                                            <ControlTemplate.Triggers>
                                                <Trigger Property="IsMouseOver" Value="True">
                                                    <Setter TargetName="Row" Property="Background" Value="#F6F7FA"/>
                                                </Trigger>
                                                <Trigger Property="IsSelected" Value="True">
                                                    <Setter TargetName="Row" Property="Background" Value="#EDF2FF"/>
                                                    <Setter TargetName="Circle" Property="Fill" Value="#405FA2"/>
                                                    <Setter TargetName="Circle" Property="Stroke" Value="#405FA2"/>
                                                    <Setter TargetName="Tick" Property="Visibility" Value="Visible"/>
                                                </Trigger>
                                                <Trigger Property="IsKeyboardFocused" Value="True">
                                                    <Setter TargetName="Row" Property="BorderBrush" Value="#95ABDA"/>
                                                </Trigger>
                                            </ControlTemplate.Triggers>
                                        </ControlTemplate>
                                    </Setter.Value>
                                </Setter>
                            </Style>
                        </ListBox.ItemContainerStyle>
                    </ListBox>
                </Border>
                <UniformGrid x:Name="Actions" Grid.Row="2" Columns="2" Margin="0,9,0,0" Height="33">
                    <Button Margin="0,0,4,0" Background="#FFD966" BorderBrush="#D9C97A"/>
                    <Button Margin="4,0,0,0" Background="#FFE9A8" BorderBrush="#D9C97A"/>
                </UniformGrid>
            </Grid>
        </DataTemplate>
        <DataTemplate x:Key="UndatedList">
            <Grid Margin="0,10,0,0" Background="#FFF8DC">
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>
                <TextBlock x:Name="Intro" Grid.Row="0" Margin="2,0,0,8" Foreground="#75692F"
                           FontWeight="Normal" TextWrapping="Wrap"/>
                <Grid Grid.Row="1" Margin="0,0,0,8">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <TextBox x:Name="InputBox" Height="30" VerticalContentAlignment="Center" Padding="6,0" BorderBrush="#D9C97A"/>
                    <Button x:Name="AddBtn" Grid.Column="1" Content="添加" Width="56" Height="30" Margin="6,0,0,0" Background="#FFD966" BorderBrush="#D9C97A"/>
                    <Button x:Name="MultiBtn" Grid.Column="2" Content="多选" Width="48" Height="30" Margin="6,0,0,0"
                            Background="#FFE9A8" BorderBrush="#D9C97A" ToolTip="一次移动多条任务，保留子任务和进展"/>
                </Grid>
                <Border Grid.Row="2" Background="White" BorderBrush="#E0D9B0" BorderThickness="1" CornerRadius="6" Padding="8">
                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                        <StackPanel x:Name="TaskList"/>
                    </ScrollViewer>
                </Border>
                <DockPanel Grid.Row="3" Margin="0,8,0,0">
                    <Button x:Name="HideDone" Content="隐藏已完成" DockPanel.Dock="Right" Padding="8,2" Background="#FFE9A8" BorderBrush="#D9C97A"/>
                    <TextBlock x:Name="CountText" TextWrapping="Wrap" VerticalAlignment="Center" Foreground="#8A7D3A"/>
                </DockPanel>
            </Grid>
        </DataTemplate>
    </Window.Resources>
    <Grid Margin="12">
        <TabControl x:Name="Tabs" BorderThickness="0" Background="#FFF8DC">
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
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <TextBox x:Name="InputBox" Height="30" VerticalContentAlignment="Center" Padding="6,0" BorderBrush="#D9C97A"/>
                        <Button x:Name="AddBtn" Grid.Column="1" Content="添加" Width="56" Height="30" Margin="6,0,0,0" Background="#FFD966" BorderBrush="#D9C97A"/>
                        <Button x:Name="MultiBtn" Grid.Column="2" Content="多选" Width="48" Height="30" Margin="6,0,0,0"
                                Background="#FFE9A8" BorderBrush="#D9C97A" ToolTip="一次移动多条任务，保留子任务和进展"/>
                    </Grid>
                    <Border Grid.Row="2" Background="White" BorderBrush="#E0D9B0" BorderThickness="1" CornerRadius="6" Padding="8">
                        <ScrollViewer VerticalScrollBarVisibility="Auto">
                            <StackPanel x:Name="TaskList"/>
                        </ScrollViewer>
                    </Border>
                    <DockPanel Grid.Row="3" Margin="0,8,0,0">
                        <Button x:Name="HideDone" Content="隐藏已完成" DockPanel.Dock="Right" Padding="8,2" Background="#FFE9A8" BorderBrush="#D9C97A"/>
                        <StackPanel VerticalAlignment="Center">
                            <TextBlock x:Name="CountText" TextWrapping="Wrap" Foreground="#8A7D3A"/>
                            <TextBlock x:Name="CarryWarning" Visibility="Collapsed" Foreground="#9A4B1E"
                                       FontSize="11" TextWrapping="Wrap" Text="顺延未保存，一分钟后重试"/>
                        </StackPanel>
                    </DockPanel>
                </Grid>
            </TabItem>
            <TabItem x:Name="TodoTab" Header="To Do" FontWeight="Bold"/>
            <TabItem x:Name="OngoingTab" Header="持续任务" FontWeight="Bold"/>
        </TabControl>
        <Border x:Name="TransferNotice" Visibility="Collapsed" IsHitTestVisible="False"
                HorizontalAlignment="Center" VerticalAlignment="Bottom" Margin="0,0,0,41"
                Background="#EB494330" CornerRadius="8" Padding="12,6">
            <TextBlock Foreground="White"/>
        </Border>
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
$CarryWarning = $window.FindName('CarryWarning')

function New-UndatedPage($tabName, $key, $intro) {
    $tab = $window.FindName($tabName)
    $view = $window.Resources['UndatedList'].LoadContent()
    $tab.Content = $view
    $view.FindName('Intro').Text = $intro
    return @{
        Key = $key
        InputBox = $view.FindName('InputBox')
        AddButton = $view.FindName('AddBtn')
        MultiButton = $view.FindName('MultiBtn')
        Panel = $view.FindName('TaskList')
        HideButton = $view.FindName('HideDone')
        CountText = $view.FindName('CountText')
        HideDone = $false
    }
}

$TodoPage = New-UndatedPage 'TodoTab' $TodoKey '待定的事放这里。点「转」移到今天或持续任务。'
$OngoingPage = New-UndatedPage 'OngoingTab' $OngoingKey '多天推进的事放这里。点「转」可移动或复制到今天。'
$UndatedPages = @($TodoPage, $OngoingPage)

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

# ================= 原地编辑标题 =================
$script:activeTitle = $null

function Save-TaskTitle($box) {
    if (-not $box) { return $true }
    $item = $box.Tag
    $old = $item.text
    if ($box.Text -ceq $old) { return $true }
    $text = $box.Text.Trim()
    if (-not $text -or $text -ceq $old) {
        $box.Text = $old
        return $true
    }

    $item.text = $text
    try {
        Save-Notes
    } catch {
        $item.text = $old
        Show-Notice '标题保存失败，按 Enter 重试或 Esc 取消'
        return $false
    }
    $box.Text = $text

    # A full redraw on focus loss would swallow the next click and close text selections.
    [Windows.Automation.AutomationProperties]::SetName($box.DataContext, "切换完成状态 · $text")
    foreach ($control in $box.Parent.Children) {
        if ($control -is [Windows.Controls.Button] -and $control.Tag -eq $item) {
            [Windows.Automation.AutomationProperties]::SetName($control, "$text，$($control.ToolTip)")
        }
    }
    if ($script:editingItem -eq $item) {
        foreach ($panel in $box.Parent.Parent.Children) {
            if ($panel -is [Windows.Controls.Border] -and $panel.Tag -eq $item) {
                $heading = $panel.FindName('Heading')
                $heading.Text = '写进展 · ' + $text
                $heading.ToolTip = $text
            }
        }
    }
    return $true
}

function Add-TaskTitle($row, $tag, $archived) {
    $item = if ($tag.Sub) { $tag.Sub } else { $tag.Task }
    $check = [Windows.Controls.CheckBox]::new()
    $check.Tag = $tag
    $check.VerticalAlignment = 'Top'
    $check.VerticalContentAlignment = 'Center'
    $check.MinHeight = 23
    $check.IsChecked = [bool]$item.done
    [void]$row.Children.Add($check)
    if ($archived) {
        $check.Content = New-StyledText $item.text ([bool]$item.done)
        $check.IsEnabled = $false
        return
    }

    $toggle = if ($tag.Sub) { $onSubToggle } else { $onTaskToggle }
    $check.Width = 18
    $check.Add_Checked($toggle)
    $check.Add_Unchecked($toggle)
    [Windows.Controls.DockPanel]::SetDock($check, 'Left')
    [Windows.Automation.AutomationProperties]::SetName($check, "切换完成状态 · $($item.text)")

    $box = [Windows.Controls.TextBox]::new()
    $box.DataContext = $check
    $box.Style = $window.Resources['TaskTitle']
    $box.Tag = $item
    $box.Text = $item.text
    # Let native clicks position the caret. Keep unhandled clicks out of the parent ScrollViewer.
    $box.Add_MouseDown({
        param($sender, $e)
        if ($e.ChangedButton -eq 'Left') {
            [void]$sender.Focus()
            $e.Handled = $true
        }
    })
    $box.Add_GotKeyboardFocus({ param($sender, $e) $script:activeTitle = $sender })
    $box.Add_PreviewLostKeyboardFocus({
        param($sender, $e)
        if (-not (Save-TaskTitle $sender)) { $e.Handled = $true }
    })
    $box.Add_LostKeyboardFocus({
        param($sender, $e)
        if ($script:activeTitle -eq $sender) { $script:activeTitle = $null }
    })
    $box.Add_PreviewKeyDown({
        param($sender, $e)
        if ($e.Key -notin 'Return','Escape') { return }
        $e.Handled = $true
        if ($e.Key -eq 'Escape') { $sender.Text = $sender.Tag.text }
        if (Save-TaskTitle $sender) { [Windows.Input.Keyboard]::ClearFocus() }
    })
    [void]$row.Children.Add($box)
}

# Clicking a non-focusable area should finish editing too.
$window.Add_PreviewMouseDown({
    param($sender, $e)
    $box = $script:activeTitle
    if (-not $box -or $box -eq $e.OriginalSource) { return }
    if ($e.OriginalSource -isnot [Windows.Media.Visual] -or -not $box.IsAncestorOf($e.OriginalSource)) {
        if (Save-TaskTitle $box) { [Windows.Input.Keyboard]::ClearFocus() }
        else { $e.Handled = $true }
    }
})
$window.Add_Closing({
    param($sender, $e)
    if (-not (Save-TaskTitle $script:activeTitle)) { $e.Cancel = $true }
})

# ================= 事件处理（共用，通过 Tag 区分对象） =================
$onTaskToggle = {
    param($s, $e)
    $task = $s.Tag.Task
    $v = [bool]$s.IsChecked
    $task.done = $v
    foreach ($sub in $task.subs) { $sub.done = $v }
    Save-Notes
    Render-AllTasks
}

$onSubToggle = {
    param($s, $e)
    $tag = $s.Tag
    $tag.Sub.done = [bool]$s.IsChecked
    $all = $true
    foreach ($x in $tag.Task.subs) { if (-not $x.done) { $all = $false; break } }
    if ($tag.Task.subs.Count -gt 0) { $tag.Task.done = $all }
    Save-Notes
    Render-AllTasks
}

$onDeleteTask = {
    param($s, $e)
    $l = Get-List $s.Tag.Key
    $l.Remove($s.Tag.Task)
    Save-Notes
    Render-AllTasks
}

$onDeleteSub = {
    param($s, $e)
    $s.Tag.Task.subs.Remove($s.Tag.Sub)
    Save-Notes
    Render-AllTasks
}

$onAddSub = {
    param($s, $e)
    $task = $s.Tag.Task
    $text = Show-InputDialog '添加子任务' ('为「' + $task.text + '」添加子任务：')
    if ($text) {
        [void]$task.subs.Add([pscustomobject]@{ text = $text; done = $false; updates = (Copy-Updates $null) })
        Save-Notes
        Render-AllTasks
    }
}

$onEditTask = {
    param($s, $e)
    $task = $s.Tag.Task
    $text = Show-InputDialog '编辑任务' '任务内容：' $task.text
    if ($text) {
        $task.text = $text
        Save-Notes
        Render-AllTasks
    }
}

$onEditSub = {
    param($s, $e)
    $tag = $s.Tag
    $text = Show-InputDialog '编辑子任务' '子任务内容：' $tag.Sub.text
    if ($text) {
        $tag.Sub.text = $text
        Save-Notes
        Render-AllTasks
    }
}

# ================= 任务流转 =================
$notice = $window.FindName('TransferNotice')
$noticeTimer = [Windows.Threading.DispatcherTimer]::new()
$noticeTimer.Interval = [TimeSpan]::FromSeconds(2)
$noticeTimer.Add_Tick({ $noticeTimer.Stop(); $notice.Visibility = 'Collapsed' })

function Invoke-TaskTransfer($key, [object[]]$tasks, $destination, $label) {
    if (-not $tasks.Count) { return }

    $today = [datetime]::Today
    $to = if ($destination -in 'today','copyToday') { $today.ToString('yyyy-MM-dd') } else { $destination }
    if ($to -eq $key) { return }
    $copy = $destination -eq 'copyToday'

    # Change neither live list until both sides have been saved together.
    $pending = $global:notes.Clone()
    $target = [Collections.ArrayList]::new()
    if ($pending.ContainsKey($to)) { $target.AddRange($pending[$to]) }
    $moves = [Collections.ArrayList]::new()
    if (-not $copy) { $pending[$key] = $pending[$key].Clone() }
    foreach ($task in $tasks) {
        if ($task.carry.to -or -not $pending[$key].Contains($task)) { return }
        if ($copy) {
            $item = Copy-DailyTask $task
        } else {
            $pending[$key].Remove($task)
            # Keep the same subtask and progress objects, including subtask drafts.
            $item = $task.PSObject.Copy()
            if (-not $item.created -and $key -notin $TodoKey,$OngoingKey) { $item.created = $key }
            if ($destination -eq 'today' -and $item.carry -and $item.carry.from -ne $today.AddDays(-1).ToString('yyyy-MM-dd')) {
                # Time spent outside the calendar does not count as daily rollovers.
                $item.carry = [pscustomobject]@{
                    origin = $task.carry.origin; from = ''; to = ''; times = Get-CarryCount $task.carry
                }
            }
            [void]$moves.Add(@{ Source = $task; Target = $item })
        }
        [void]$target.Add($item)
    }
    $pending[$to] = $target
    try {
        Save-Notes -Data $pending
    } catch {
        [void][Windows.MessageBox]::Show($window, "操作未保存，原任务已保留。$($_.Exception.Message)", '工作便签')
        return
    }
    $global:notes = $pending
    foreach ($move in $moves) { Move-UpdateDraft $move.Source $move.Target }
    if ($script:batch) {
        $label += " · $($tasks.Count) 项"
        Close-TaskSelection
    }
    if ($destination -in 'today','copyToday') { $script:currentDate = $to }
    Render-AllTasks
    Show-Notice "已$label"
}

function Show-Notice($message) {
    $notice.Child.Text = $message
    $notice.Visibility = 'Visible'
    $noticeTimer.Stop()
    $noticeTimer.Start()
}

function Get-MoveChoices($key) {
    $choices = [ordered]@{}
    if ($key -in $TodoKey,$OngoingKey) { $choices['移到今天'] = 'today' }
    if ($key -ne $TodoKey) { $choices['移到 To Do'] = $TodoKey }
    if ($key -ne $OngoingKey) { $choices['移到持续任务'] = $OngoingKey }
    return $choices
}

function New-TransferButton($tag) {
    $button = New-SmallButton '转' '移动任务，保留子任务和进展'
    $menu = [Windows.Controls.ContextMenu]::new()
    $choices = Get-MoveChoices $tag.Key
    if ($tag.Key -eq $OngoingKey) { $choices['复制到今天'] = 'copyToday' }
    foreach ($choice in $choices.GetEnumerator()) {
        if ($choice.Value -eq 'copyToday') { [void]$menu.Items.Add([Windows.Controls.Separator]::new()) }
        $action = [Windows.Controls.MenuItem]::new()
        $action.Header = $choice.Key
        $action.Tag = @{ Source = $tag; Destination = $choice.Value }
        $action.Add_Click({
            param($sender, $e)
            $source = $sender.Tag.Source
            Invoke-TaskTransfer $source.Key $source.Task $sender.Tag.Destination $sender.Header
        })
        [void]$menu.Items.Add($action)
    }
    $button.ContextMenu = $menu
    $button.Add_Click({
        param($sender, $e)
        $sender.ContextMenu.PlacementTarget = $sender
        $sender.ContextMenu.Placement = 'Bottom'
        $sender.ContextMenu.IsOpen = $true
    })
    return $button
}

# ================= 批量移动 =================
$script:batch = $null
$taskTabs = $window.FindName('Tabs')

function Close-TaskSelection {
    if (-not $script:batch) { return }
    $state = $script:batch
    $script:batch = $null
    $state.Tab.Content = $state.Original
}

function Update-TaskSelection {
    $state = $script:batch
    if (-not $state) { return }
    $count = $state.Rows.SelectedItems.Count
    $total = $state.Rows.Items.Count
    $state.View.FindName('SelectionCount').Text = "$($state.Prefix)已选 $count / $total 项"
    $state.View.FindName('SelectAll').Content = if ($count -eq $total) { '全不选' } else { '全选' }
    $state.View.FindName('Actions').IsEnabled = $count -gt 0
}

function Open-TaskSelection($source) {
    if ($script:batch -or -not $source.Tasks.Count) { return }
    $view = $window.Resources['BatchView'].LoadContent()
    $rows = $view.FindName('Rows')
    foreach ($task in $source.Tasks) {
        $row = [Windows.Controls.ListBoxItem]::new()
        $row.Tag = $task
        $content = [Windows.Controls.StackPanel]::new()
        [void]$content.Children.Add((New-StyledText $task.text (Test-TaskFullyDone $task)))
        $details = @()
        if ($task.subs.Count) { $details += "子任务 $(Get-ProgressText $task)" }
        if ($task.updates.Count) { $details += $task.updates[-1].text -replace '\s+', ' ' }
        if ($details.Count) {
            $line = [Windows.Controls.TextBlock]::new()
            $line.Text = $details -join ' · '
            $line.Margin = '2,3,0,0'
            $line.Foreground = '#766F63'
            $line.FontWeight = 'Normal'
            $line.FontSize = 12
            $line.TextTrimming = 'CharacterEllipsis'
            [void]$content.Children.Add($line)
        }
        $row.Content = $content
        [Windows.Automation.AutomationProperties]::SetName($row, $task.text)
        [void]$rows.Items.Add($row)
    }

    $index = 0
    foreach ($choice in (Get-MoveChoices $source.Key).GetEnumerator()) {
        $button = $view.FindName('Actions').Children[$index++]
        $button.Content = $choice.Key
        $button.Tag = $choice.Value
        $button.Add_Click({
            param($sender, $e)
            # Enumerate the displayed rows, preserving source order regardless of click order.
            $selected = @(foreach ($row in $script:batch.Rows.Items) {
                if ($row.IsSelected) { $row.Tag }
            })
            Invoke-TaskTransfer $script:batch.Key $selected $sender.Tag $sender.Content
        })
    }
    $view.FindName('Cancel').Add_Click({ Close-TaskSelection })
    $view.FindName('SelectAll').Add_Click({
        $list = $script:batch.Rows
        if ($list.SelectedItems.Count -eq $list.Items.Count) { $list.UnselectAll() } else { $list.SelectAll() }
    })
    $rows.Add_SelectionChanged({ Update-TaskSelection })
    $tab = $taskTabs.SelectedItem
    $prefix = ''
    if ($source.Key -notin $TodoKey,$OngoingKey) {
        $day = [datetime]::ParseExact($source.Key, 'yyyy-MM-dd', $null)
        $prefix = $day.ToString('M月d日') + ' · '
    }
    $script:batch = @{
        Key = $source.Key; Tab = $tab; Original = $tab.Content
        View = $view; Rows = $rows; Prefix = $prefix
    }
    $notice.Visibility = 'Collapsed'
    Update-TaskSelection
    $tab.Content = $view
    [void]$rows.Focus()
}

$taskTabs.Add_SelectionChanged({
    param($sender, $e)
    if ($e.OriginalSource -eq $sender) { Close-TaskSelection }
})
$window.Add_PreviewKeyDown({
    param($sender, $e)
    if ($script:batch -and $e.Key -eq 'Escape') {
        $e.Handled = $true
        Close-TaskSelection
    }
})
$dailyMulti = $window.FindName('MultiBtn')
foreach ($button in @($dailyMulti, $TodoPage.MultiButton, $OngoingPage.MultiButton)) {
    $button.Add_Click({ param($sender, $e) Open-TaskSelection $sender.Tag })
}

# ================= 逐项进展 =================
# Keep unsaved drafts in memory only, separate from the JSON records.
$script:updateDrafts = @{}
$script:editingItem = $null

function Add-UpdateBubble($row, $item, $archived) {
    if ($archived -and -not $item.updates.Count) { return }
    $button = [Windows.Controls.Button]::new()
    $button.Template = $window.Resources['UpdateBubble']
    $button.Cursor = 'Hand'
    $button.Margin = '4,0,3,0'
    $button.VerticalAlignment = 'Top'
    $button.FontSize = 12
    $button.Tag = $item
    $button.ToolTip = '写进展'
    if ($item.updates.Count) {
        $button.Content = [string]$item.updates.Count
        $action = if ($archived) { '查看历史进展' } else { '查看或写进展' }
        $button.ToolTip = "$action · 共 $($item.updates.Count) 条"
    }
    [Windows.Automation.AutomationProperties]::SetName($button, "$($item.text)，$($button.ToolTip)")
    $button.Add_Click({ param($sender, $e) Toggle-Updates $sender.Tag })
    [Windows.Controls.DockPanel]::SetDock($button, 'Right')
    [void]$row.Children.Add($button)
}

function Format-UpdateTimestamp([string]$timestamp) {
    $time = [datetime]::MinValue
    if ([datetime]::TryParseExact($timestamp, 'yyyy-MM-dd HH:mm',
        [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$time)) {
        return $time.ToString('M月d日 HH:mm', [Globalization.CultureInfo]::InvariantCulture)
    }
    return $timestamp
}

function New-UpdateHistoryText([string]$text) {
    $box = [Windows.Controls.TextBox]::new()
    $box.IsReadOnly = $true
    $box.Background = 'Transparent'
    $box.BorderThickness = 0
    $box.Padding = 0
    $box.TextWrapping = 'Wrap'
    $box.Text = $text
    return $box
}

$onCopyText = {
    param($sender, $e)
    try {
        [Windows.Clipboard]::SetText($sender.Tag)
    } catch {
        [void][Windows.MessageBox]::Show($window, '无法写入剪贴板，请稍后再试。', '工作便签')
    }
}

. (Join-Path $scriptDir 'work-files.ps1')

function Add-UpdateCopyMenu($control, [string]$text) {
    $menu = [Windows.Controls.ContextMenu]::new()
    if ($control -is [Windows.Controls.TextBox]) {
        $selection = [Windows.Controls.MenuItem]::new()
        $selection.Header = '复制选中文字'
        $selection.Command = [Windows.Input.ApplicationCommands]::Copy
        $selection.CommandTarget = $control
        [void]$menu.Items.Add($selection)
    }

    $copy = [Windows.Controls.MenuItem]::new()
    $copy.Header = '复制完整进展'
    $copy.Tag = $text
    $copy.Add_Click($onCopyText)
    [void]$menu.Items.Add($copy)
    $control.ContextMenu = $menu
}

function Add-UpdateDetails($block, $item, $indent, $archived) {
    if ($item.updates.Count) {
        $last = $item.updates[-1]
        $preview = $window.Resources['UpdatePreview'].LoadContent()
        $preview.Margin = "$indent,2,0,4"
        $stamp = $preview.FindName('Stamp')
        $stamp.Content = Format-UpdateTimestamp $last.at
        $stamp.ToolTip = $last.at + [Environment]::NewLine + '点击查看进展历史'
        $stamp.Tag = $item
        $stamp.Add_Click({ param($sender, $e) Toggle-Updates $sender.Tag })

        $summary = $preview.FindName('Summary')
        $summary.Text = $last.text
        $summary.Tag = $last.text -replace '\r\n?|\n', ' '
        $summary.Add_PreviewKeyDown({
            param($sender, $e)
            if ($e.Key -eq 'Escape') {
                $e.Handled = $true
                [void]$sender.Parent.FindName('Stamp').Focus()
            }
        })
        Add-UpdateCopyMenu $summary $last.text
        Add-ProgressFileActions $summary $last.text $null
        [void]$block.Children.Add($preview)
    }
    if ($script:editingItem -eq $item) {
        $editor = New-UpdateEditor $item $archived
        $editor.Margin = "$indent,5,0,6"
        [void]$block.Children.Add($editor)
    }
}

function Toggle-Updates($item) {
    if ($script:editingItem -eq $item) {
        $script:editingItem = $null
    } else {
        $script:editingItem = $item
    }
    Render-AllTasks
}

function New-UpdateEditor($item, $archived) {
    [xml]$markup = @'
<Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        Background="#FFF8DC" BorderBrush="#E5D9AD" BorderThickness="1" CornerRadius="9"
        Padding="10,7" TextElement.FontWeight="Normal">
    <StackPanel>
        <DockPanel Margin="0,0,0,6">
            <Button Name="Close" DockPanel.Dock="Right" Content="×" Width="24" Height="24"
                    FontSize="17" Background="Transparent" BorderThickness="0" ToolTip="收起进展 (Esc)"/>
            <TextBlock Name="Heading" VerticalAlignment="Center" FontWeight="Bold" TextTrimming="CharacterEllipsis"/>
        </DockPanel>
        <TextBox Name="Entry" MinLines="2" MaxLines="5" Padding="7,5" AcceptsReturn="True"
                 TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" BorderBrush="#D9C97A"
                 AutomationProperties.Name="填写进展"/>
        <DockPanel Margin="0,7,0,0">
            <Button Name="Save" DockPanel.Dock="Right" Content="保存进展" Padding="10,4"
                    Background="#FFD966" BorderBrush="#E6C44E" FontWeight="Bold" IsEnabled="False"/>
            <TextBlock VerticalAlignment="Center" FontSize="11" Foreground="#625E55" Text="Ctrl + Enter"/>
        </DockPanel>
        <StackPanel Name="History"/>
    </StackPanel>
</Border>
'@
    $editor = [Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($markup))
    $editor.Tag = $item
    $editor.FindName('Heading').Text = '写进展 · ' + $item.text
    $editor.FindName('Heading').ToolTip = $item.text
    $history = $editor.FindName('History')
    for ($n = $item.updates.Count - 1; $n -ge 0; $n--) {
        $update = $item.updates[$n]
        $stamp = New-UpdateHistoryText (Format-UpdateTimestamp $update.at)
        $stamp.ToolTip = $update.at
        $stamp.Margin = '0,8,0,2'
        $stamp.Foreground = '#766F63'
        $stamp.FontSize = 11
        $body = New-UpdateHistoryText $update.text
        Add-UpdateCopyMenu $body $update.text
        $body.Margin = '0,0,0,3'
        [void]$history.Children.Add($stamp)
        [void]$history.Children.Add($body)
        Add-ProgressFileActions $body $update.text $history
    }
    $editor.Add_PreviewKeyDown({
        param($sender, $e)
        if ($e.Key -eq 'Escape') {
            $e.Handled = $true
            Toggle-Updates $sender.Tag
        }
    })
    $close = $editor.FindName('Close')
    $close.Tag = $item
    $close.Add_Click({ param($sender, $e) Toggle-Updates $sender.Tag })
    $save = $editor.FindName('Save')
    if ($archived) {
        $editor.FindName('Heading').Text = '历史进展 · ' + $item.text
        $editor.FindName('Entry').Visibility = 'Collapsed'
        $save.Parent.Visibility = 'Collapsed'
        return $editor
    }
    $save.Tag = $editor
    $save.Add_Click({ param($sender, $e) Save-Update $sender.Tag })
    $entry = $editor.FindName('Entry')
    $entry.Tag = $editor
    $entry.Add_TextChanged({
        param($sender, $e)
        $panel = $sender.Tag
        $panel.FindName('Save').IsEnabled = -not [string]::IsNullOrWhiteSpace($sender.Text)
        $script:updateDrafts[$panel.Tag] = $sender.Text
    })
    $entry.Text = [string]$script:updateDrafts[$item]
    $entry.CaretIndex = $entry.Text.Length
    $entry.Add_Loaded({ param($sender, $e) [void]$sender.Focus(); $sender.BringIntoView() })
    $entry.Add_PreviewKeyDown({
        param($sender, $e)
        if ($e.Key -eq 'Return' -and [Windows.Input.Keyboard]::Modifiers -eq 'Control') {
            $e.Handled = $true
            Save-Update $sender.Tag
        }
    })
    return $editor
}

function Save-Update($editor) {
    $text = $editor.FindName('Entry').Text.Trim()
    if (-not $text) { return }
    $updates = $editor.Tag.updates
    [void]$updates.Add([pscustomobject]@{ at = Get-Date -Format 'yyyy-MM-dd HH:mm'; text = $text })
    try {
        Save-Notes
    } catch {
        $updates.RemoveAt($updates.Count - 1)
        [void][Windows.MessageBox]::Show($window, "保存失败，请重试。$($_.Exception.Message)", '工作便签')
        return
    }
    $script:updateDrafts.Remove($editor.Tag)
    $script:editingItem = $null
    Render-AllTasks
}

# ================= 渲染 =================
function Render-TaskList($panel, $listKey, $isUndated, $hintText, $hideDone, $multiButton) {
    $panel.Children.Clear()
    $list = Get-List $listKey
    $multiButton.Tag = $null
    $multiButton.IsEnabled = $false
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

    $movable = @($visibleTasks | Where-Object { -not $_.carry.to })
    $multiButton.Tag = @{ Key = $listKey; Tasks = $movable }
    $multiButton.IsEnabled = $movable.Count -gt 0

    foreach ($task in $visibleTasks) {
        $tag = @{ Task = $task; Key = $listKey }
        $archived = -not $isUndated -and [bool]$task.carry.to
        $block = New-Object System.Windows.Controls.StackPanel

        $row = New-Object System.Windows.Controls.DockPanel
        $row.Margin = '0,6,0,3'

        $actions = [Windows.Controls.Primitives.UniformGrid]::new()
        $actions.VerticalAlignment = 'Top'
        $actions.Columns = 1
        [Windows.Controls.DockPanel]::SetDock($actions, 'Right')
        [void]$row.Children.Add($actions)
        if (-not $archived) {
            $actions.Columns = 4
            $row.Tag = $actions
            $row.Add_SizeChanged({
                param($sender, $e)
                if ($e.WidthChanged) {
                    # Keep room for a readable title in a narrow sticky note.
                    $sender.Tag.Columns = if ($e.NewSize.Width -lt 270) { 2 } else { 4 }
                }
            })
            $subBtn = New-SmallButton '子' '添加子任务'
            $subBtn.Tag = $tag
            $subBtn.Add_Click($onAddSub)
            [void]$actions.Children.Add($subBtn)

            $editBtn = New-SmallButton '改' '编辑任务'
            $editBtn.Tag = $tag
            $editBtn.Add_Click($onEditTask)
            [void]$actions.Children.Add($editBtn)
            [void]$actions.Children.Add((New-TransferButton $tag))
        }
        $del = New-SmallButton 'x' '删除任务'
        $del.Tag = $tag
        $del.Add_Click($onDeleteTask)
        [void]$actions.Children.Add($del)
        Add-UpdateBubble $row $task $archived

        $badge = New-Object System.Windows.Controls.TextBlock
        $badge.Text = Get-ProgressText $task
        $badge.FontSize = 11
        $badge.VerticalAlignment = 'Center'
        $badge.Margin = '4,0,0,0'
        if ($task.subs.Count -gt 0 -and $task.done) { $badge.Foreground = '#4E9A51' } else { $badge.Foreground = '#8A7D3A' }
        [System.Windows.Controls.DockPanel]::SetDock($badge, 'Right')
        [void]$row.Children.Add($badge)

        Add-TaskTitle $row $tag $archived

        [void]$block.Children.Add($row)
        if (-not $isUndated -and $task.carry) {
            $note = [Windows.Controls.TextBlock]::new()
            $note.Text = Get-CarryLabel $task $listKey $script:calendarDay
            $note.Margin = '20,0,0,3'
            $note.FontSize = 11.5
            $note.FontWeight = 'Normal'
            $note.TextWrapping = 'Wrap'
            $note.Foreground = if ($archived) { '#93571A' } else { '#405FA2' }
            $note.ToolTip = "最初日期 $($task.carry.origin)"
            if ($task.carry.from) { $note.ToolTip += " · 来自 $($task.carry.from)" }
            if ($task.carry.to) { $note.ToolTip += " · 转至 $($task.carry.to)" }
            [void]$block.Children.Add($note)
        }
        Add-UpdateDetails $block $task 20 $archived

        foreach ($sub in @($task.subs.ToArray())) {
            if ($hideDone -and [bool]$sub.done) { continue }
            $srow = New-Object System.Windows.Controls.DockPanel
            $srow.Margin = '26,3,0,2'

            if (-not $archived) {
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
            }
            Add-UpdateBubble $srow $sub $archived

            Add-TaskTitle $srow @{ Task = $task; Sub = $sub; Key = $listKey } $archived

            [void]$block.Children.Add($srow)
            Add-UpdateDetails $block $sub 46 $archived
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
    $done = Get-HiddenTaskCount $list
    $text = "共 $($list.Count) 项 · 已完成 $done"
    $out = @($list | Where-Object { $_.carry.to }).Count
    $inCount = @($list | Where-Object { $_.carry.from }).Count
    if ($out) { $text += " · 已顺延 $out" }
    elseif ($inCount) { $text += " · 转入 $inCount" }
    if ($script:hideDailyDone) {
        $hidden = Get-HiddenTaskCount $list
        $text += " · 隐藏 $hidden"
    }
    $CountText.Text = $text
}

function Set-HideButton($button, $hideDone) {
    if ($hideDone) {
        $button.Content = '显示已完成'
        $button.ToolTip = '重新显示已完成的任务，可取消勾选继续处理'
    } else {
        $button.Content = '隐藏已完成'
        $button.ToolTip = '暂时隐藏已划掉的任务，不会删除'
    }
}

function Update-HideButtons {
    Set-HideButton $HideDone $script:hideDailyDone
    foreach ($page in $UndatedPages) { Set-HideButton $page.HideButton $page.HideDone }
}

function Render-Daily {
    $today = Get-Date -Format 'yyyy-MM-dd'
    $suffix = ''
    if ($script:currentDate -eq $today) { $suffix = ' (今天)' }
    $d = [datetime]::ParseExact($script:currentDate, 'yyyy-MM-dd', $null)
    $weekNames = @('周日','周一','周二','周三','周四','周五','周六')
    $DateText.Text = $script:currentDate + ' ' + $weekNames[[int]$d.DayOfWeek] + $suffix
    Render-TaskList $TaskList $script:currentDate $false '还没有事项，在上方输入后按回车添加' $script:hideDailyDone $dailyMulti
    Update-Count
}

function Render-Undated($page) {
    Render-TaskList $page.Panel $page.Key $true '还没有事项，在上方输入后按回车添加' $page.HideDone $page.MultiButton
    $list = Get-List $page.Key
    $done = Get-HiddenTaskCount $list
    $text = "共 $($list.Count) 项 · 已完成 $done"
    if ($page.HideDone) { $text += " · 隐藏 $done" }
    $page.CountText.Text = $text
}

function Render-AllTasks {
    Render-Daily
    foreach ($page in $UndatedPages) { Render-Undated $page }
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

function Add-UndatedTask($page) {
    $text = $page.InputBox.Text.Trim()
    if (-not $text) { return }
    [void](Get-List $page.Key).Add((New-TaskObj $text (Get-Date -Format 'yyyy-MM-dd')))
    Save-Notes
    $page.InputBox.Clear()
    Render-Undated $page
    [void]$page.InputBox.Focus()
}

$AddBtn.Add_Click({ Add-Task })
$InputBox.Add_KeyDown({ if ($_.Key -eq 'Return') { Add-Task } })
foreach ($page in $UndatedPages) {
    $page.AddButton.Tag = $page
    $page.AddButton.Add_Click({ param($sender, $e) Add-UndatedTask $sender.Tag })
    $page.InputBox.Tag = $page
    $page.InputBox.Add_KeyDown({
        param($sender, $e)
        if ($e.Key -eq 'Return') { Add-UndatedTask $sender.Tag }
    })
    $page.HideButton.Tag = $page
    $page.HideButton.Add_Click({
        param($sender, $e)
        $sender.Tag.HideDone = -not $sender.Tag.HideDone
        Update-HideButtons
        Render-Undated $sender.Tag
    })
}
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

function Open-Today {
    if (-not (Save-TaskTitle $script:activeTitle)) { return }
    Close-TaskSelection
    $window.FindName('Tabs').SelectedIndex = 0
    $script:currentDate = Get-Date -Format 'yyyy-MM-dd'
    $script:hideDailyDone = $false
    Update-HideButtons
    Render-Daily
    if ($window.WindowState -eq 'Minimized') { $window.WindowState = 'Normal' }
    [void]$window.Activate()
    [void]$InputBox.Focus()
}

# Check at launch and when the local calendar date changes, including after sleep.
$script:calendarDay = ''
$script:retryAfter = [datetime]::MinValue
function Sync-Calendar([string]$today) {
    if ($script:calendarDay -eq $today -or [datetime]::Now -lt $script:retryAfter) { return }
    if (-not (Save-TaskTitle $script:activeTitle)) {
        $script:retryAfter = [datetime]::Now.AddMinutes(1)
        return
    }
    if ($script:batch -and $script:batch.Key -notin $TodoKey,$OngoingKey) { Close-TaskSelection }
    try {
        Invoke-DailyCarry $today
        $CarryWarning.Visibility = 'Collapsed'
    } catch {
        $script:retryAfter = [datetime]::Now.AddMinutes(1)
        $CarryWarning.ToolTip = $_.Exception.Message
        $CarryWarning.Visibility = 'Visible'
        Render-Daily
        return
    }
    if ($script:currentDate -eq $script:calendarDay) { $script:currentDate = $today }
    $script:calendarDay = $today
    Render-Daily
}

$signalTimer = [Windows.Threading.DispatcherTimer]::new()
$signalTimer.Interval = [TimeSpan]::FromMilliseconds(500)
$signalTimer.Add_Tick({
    if ($window.OwnedWindows.Count -gt 0) { return }
    Sync-Calendar ([datetime]::Today.ToString('yyyy-MM-dd'))
    if ($showToday.WaitOne(0)) { Open-Today }
})
$window.Add_Closed({ $signalTimer.Stop(); $noticeTimer.Stop(); $showToday.Dispose() })
$signalTimer.Start()

$workArea = [System.Windows.SystemParameters]::WorkArea
$window.Left = $workArea.Right - $window.Width - 24
$window.Top = $workArea.Bottom - $window.Height - 24

Update-HideButtons
Sync-Calendar $script:currentDate
foreach ($page in $UndatedPages) { Render-Undated $page }
[void]$InputBox.Focus()
[void]$window.ShowDialog()
