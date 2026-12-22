# 常用文件只保存本机路径和类型。渲染列表、查看进展时不访问目标磁盘。
function Get-ProgressPaths([string]$text) {
    # Keep spaces inside paths. Resolve trailing prose only when the user clicks.
    $pattern = '(?i)(?:(?<![a-z0-9])[a-z]:(?!//)[\\/]|\\\\[^\\/:*?"<>|\s]+\\)(?:(?![a-z]:[\\/]|\\\\)[^:*?"<>|\x00-\x1f“”「」『』，。；、])*'
    $seen = @{}
    foreach ($match in [regex]::Matches($text, $pattern)) {
        $path = $match.Value.Trim().TrimEnd([char[]]"',;").TrimEnd()
        if (!$seen.ContainsKey($path)) {
            $seen[$path] = $true
            $path
        }
    }
}

function Resolve-NotePath([string]$path, [switch]$FromProgress) {
    $path = $path.Trim().Trim('"').Replace('/', '\')
    if ($path -notmatch '^(?:[A-Za-z]:\\|\\\\(?![.?]\\)[^\\/:*?"<>|]+\\[^\\/:*?"<>|]+)' -or
        $path.Substring(2) -match '[:*?"<>|\x00-\x1f]') { return }
    while ($path) {
        try {
            $full = [IO.Path]::GetFullPath($path)
            if ($full.Length -gt [IO.Path]::GetPathRoot($full).Length) { $full = $full.TrimEnd('\') }
            $folder = [IO.Directory]::Exists($full)
            if ($folder -or [IO.File]::Exists($full)) {
                return [pscustomobject]@{ path = $full; folder = $folder }
            }
        } catch [ArgumentException] { return }
          catch [NotSupportedException] { return }
          catch [IO.PathTooLongException] { return }
        if (!$FromProgress -or $path -notmatch '^(.+\S)\s+[^\\\s]+$') { return }
        $path = $Matches[1]
    }
}

function Show-FileNotice([string]$message) {
    [void][Windows.MessageBox]::Show($window, $message, '常用文件')
}

function Open-NotePath([string]$path, [switch]$FromProgress) {
    $target = Resolve-NotePath $path -FromProgress:$FromProgress
    if (!$target) {
        Show-FileNotice "找不到文件或文件夹，请检查路径或确认它是否已移动。$([Environment]::NewLine)$path"
        return
    }
    if (!$target.folder -and [IO.Path]::GetExtension($target.path) -match '^\.(exe|com|cmd|bat|ps1|vbs|vbe|js|jse|wsf|wsh|hta|msi|msp|reg|scr|cpl|lnk|url)$') {
        $question = "这个文件可能运行程序。确认打开吗？$([Environment]::NewLine)$($target.path)"
        if ([Windows.MessageBox]::Show($window, $question, '打开文件', 'YesNo', 'Warning', 'No') -ne 'Yes') { return }
    }
    try {
        # Use the file association directly. No command line is built from the note.
        $info = [Diagnostics.ProcessStartInfo]::new()
        $info.UseShellExecute = $true
        $info.FileName = $target.path
        [void][Diagnostics.Process]::Start($info)
    } catch {
        Show-FileNotice "无法打开 $($target.path)$([Environment]::NewLine)$($_.Exception.Message)"
    }
}

function Save-FileLinks([array]$links) {
    $pending = $global:notes.Clone()
    $pending['_files'] = @($links)
    try {
        Save-Notes -Data $pending
    } catch {
        Show-FileNotice "常用文件未能保存。$([Environment]::NewLine)$($_.Exception.Message)"
        return $false
    }
    $global:notes = $pending
    Render-FileLinks
    return $true
}

function Add-FileLinks([string[]]$paths, [switch]$FromProgress) {
    $existing = @{}
    foreach ($link in $global:notes['_files']) { $existing[$link.path] = $true }
    $new = [Collections.ArrayList]::new()
    $missing = @()
    foreach ($path in $paths) {
        $link = Resolve-NotePath $path -FromProgress:$FromProgress
        if (!$link) { $missing += $path; continue }
        if (!$existing.ContainsKey($link.path)) {
            $existing[$link.path] = $true
            [void]$new.Add($link)
        }
    }
    if ($missing.Count) { Show-FileNotice ("未找到以下路径，请检查文件位置。" + [Environment]::NewLine + ($missing -join [Environment]::NewLine)) }
    if ($new.Count) {
        $links = @($new) + @(foreach ($link in $global:notes['_files']) { $link })
        if (!(Save-FileLinks $links)) { return }
        $FileTab.FindName('FileStatus').Text = "已添加 $($new.Count) 项"
        $FileTab.FindName('FileScroll').ScrollToTop()
    } elseif ($missing.Count) { return }
    else { $FileTab.FindName('FileStatus').Text = '已在常用文件中' }
    $FileTab.IsSelected = $true
}

function Add-ProgressFileActions($control, [string]$text, $history) {
    $paths = @(Get-ProgressPaths $text)
    for ($i = 0; $i -lt $paths.Count; $i++) {
        $path = $paths[$i]
        $suffix = if ($paths.Count -gt 1) { " $($i + 1)" } else { '' }
        if ($history) {
            $row = [Windows.Controls.WrapPanel]::new()
            $row.Margin = '0,0,0,3'
            [void]$history.Children.Add($row)
        }
        foreach ($label in '打开路径','加入常用') {
            $action = if ($label -eq '打开路径') {
                { param($sender, $e) Open-NotePath $sender.Tag -FromProgress }
            } else {
                { param($sender, $e) Add-FileLinks $sender.Tag -FromProgress }
            }
            $menuItem = [Windows.Controls.MenuItem]::new()
            $menuItem.Header = $label + $suffix
            $menuItem.Tag = $path
            $menuItem.ToolTip = $path
            $menuItem.Add_Click($action)
            [void]$control.ContextMenu.Items.Add($menuItem)
            if ($history) {
                $button = [Windows.Controls.Button]::new()
                $button.Content = $label + $suffix
                $button.Tag = $path
                $button.ToolTip = $path
                $button.Style = $FileTab.Resources['FileAction']
                $button.Margin = '0,0,8,0'
                $button.Add_Click($action)
                [void]$row.Children.Add($button)
            }
        }
    }
}

function Render-FileLinks {
    $list = $FileTab.FindName('FileList')
    $list.Children.Clear()
    foreach ($link in $global:notes['_files']) {
        $path = $link.path
        $name = [IO.Path]::GetFileName($path)
        if (!$name) { $name = $path }
        $row = $FileTab.Resources['FileRow'].LoadContent()
        $open = $row.FindName('Open')
        $open.Style = $FileTab.Resources['FileAction']
        $open.Tag = $path
        $open.ToolTip = $path
        [Windows.Automation.AutomationProperties]::SetName($open, "打开 $name")
        $open.Add_Click({ param($sender, $e) Open-NotePath $sender.Tag })
        $row.FindName('Title').Text = $name
        $row.FindName('Location').Text = [IO.Path]::GetDirectoryName($path)
        if ($link.folder) {
            $row.FindName('FileIcon').Visibility = 'Collapsed'
            $row.FindName('FolderIcon').Visibility = 'Visible'
        }

        $menu = [Windows.Controls.ContextMenu]::new()
        $copy = [Windows.Controls.MenuItem]::new()
        $copy.Header = '复制路径'
        $copy.Tag = $path
        $copy.Add_Click($onCopyText)
        [void]$menu.Items.Add($copy)
        $remove = [Windows.Controls.MenuItem]::new()
        $remove.Header = '移出常用'
        $remove.Tag = $path
        $remove.Add_Click({
            param($sender, $e)
            $remaining = @($global:notes['_files'] | Where-Object { $_.path -ne $sender.Tag })
            if (Save-FileLinks $remaining) { $FileTab.FindName('FileStatus').Text = '已移出常用，原文件保留' }
        })
        [void]$menu.Items.Add($remove)
        $open.ContextMenu = $menu
        $more = $row.FindName('More')
        $more.Style = $FileTab.Resources['FileAction']
        $more.ContextMenu = $menu
        $more.Add_Click({
            param($sender, $e)
            $sender.ContextMenu.PlacementTarget = $sender
            $sender.ContextMenu.IsOpen = $true
        })
        [void]$list.Children.Add($row)
    }
    $FileTab.FindName('EmptyHint').Visibility = if ($list.Children.Count) { 'Collapsed' } else { 'Visible' }
    $FileTab.FindName('FileCount').Text = "共 $($list.Children.Count) 项"
}

function Get-FileDropEffect($e) {
    if ($e.Data.GetDataPresent([Windows.DataFormats]::FileDrop)) {
        if ($e.AllowedEffects -band [Windows.DragDropEffects]::Link) { return 'Link' }
        if ($e.AllowedEffects -band [Windows.DragDropEffects]::Copy) { return 'Copy' }
    }
    return 'None'
}

[xml]$fileMarkup = @'
<TabItem xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
         xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
         Header="常用文件" FontWeight="Bold">
    <TabItem.Resources>
        <Style x:Key="FileAction" TargetType="Button">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#405FA2"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Padding" Value="4,3"/>
            <Setter Property="FontWeight" Value="Normal"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Hit" Background="{TemplateBinding Background}" CornerRadius="5"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Hit" Property="Background" Value="#EFF3FF"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Hit" Property="Background" Value="#DFE8FF"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <DataTemplate x:Key="FileRow">
            <Border BorderBrush="#F0E8C0" BorderThickness="0,0,0,1" Padding="0,3">
                <DockPanel>
                    <Button Name="More" DockPanel.Dock="Right" Content="•••" Width="34" Height="28" ToolTip="复制路径或移出常用"
                            AutomationProperties.Name="更多操作" HorizontalContentAlignment="Center"/>
                    <Button Name="Open" HorizontalContentAlignment="Stretch" Padding="5,7">
                        <DockPanel>
                            <Grid Width="30" Height="32" Margin="0,0,9,0">
                                <Path Name="FileIcon" Fill="#EEF3FF" Stroke="#5674AE" StrokeThickness="1.5"
                                      Data="M6,3 H17 L24,10 V29 H6 Z M17,3 V10 H24 M10,16 H20 M10,21 H18"/>
                                <Path Name="FolderIcon" Visibility="Collapsed" Stroke="#B58129" StrokeThickness="1.5"
                                      Fill="#FFE093" Data="M2,8 Q2,6 4,6 H11 L14,10 H26 Q28,10 28,12 V24 Q28,26 26,26 H4 Q2,26 2,24 Z M2,13 H28"/>
                            </Grid>
                            <StackPanel VerticalAlignment="Center">
                                <TextBlock Name="Title" FontSize="13" FontWeight="Bold" Foreground="#2C3446" TextTrimming="CharacterEllipsis"/>
                                <TextBlock Name="Location" Margin="0,3,0,0" FontSize="11.5" Foreground="#766F63" TextTrimming="CharacterEllipsis"/>
                            </StackPanel>
                        </DockPanel>
                    </Button>
                </DockPanel>
            </Border>
        </DataTemplate>
    </TabItem.Resources>
    <Grid Name="FileArea" Margin="0,10,0,0" Background="#FFF8DC" AllowDrop="True">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <DockPanel Margin="0,0,0,9">
            <Button Name="AddFiles" Content="添加文件" Height="30" Padding="12,0" Background="#FFD966" BorderBrush="#D9C97A"/>
            <Button Name="AddFolder" Content="添加文件夹" Height="30" Padding="12,0" Margin="7,0" Background="#FFE9A8" BorderBrush="#D9C97A"/>
            <TextBlock Name="FileCount" HorizontalAlignment="Right" VerticalAlignment="Center" Foreground="#8A7D3A"/>
        </DockPanel>
        <Border Grid.Row="1" Name="DropZone" BorderBrush="#E0D9B0" BorderThickness="1" CornerRadius="6" Background="White" Padding="7,4">
            <Grid>
                <ScrollViewer Name="FileScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                    <StackPanel Name="FileList"/>
                </ScrollViewer>
                <StackPanel Name="EmptyHint" VerticalAlignment="Center" HorizontalAlignment="Center" IsHitTestVisible="False">
                    <Path HorizontalAlignment="Center" Stroke="#B58129" StrokeThickness="1.6" Fill="#FFE093"
                          Data="M2,6 Q2,3 5,3 H17 L22,9 H41 Q44,9 44,12 V33 Q44,36 41,36 H5 Q2,36 2,33 Z M2,14 H44"/>
                    <TextBlock Margin="0,14,0,6" HorizontalAlignment="Center" Foreground="#584D2F" Text="拖入文件或文件夹"/>
                    <TextBlock HorizontalAlignment="Center" Foreground="#766F63" FontWeight="Normal" Text="仅保存路径，原文件留在原处"/>
                </StackPanel>
            </Grid>
        </Border>
        <TextBlock Name="FileStatus" Grid.Row="2" Margin="2,9,0,1" Foreground="#766F63" FontSize="12"
                   FontWeight="Normal" TextWrapping="Wrap" Text="点击名称打开，右键可复制路径或移出常用。"/>
    </Grid>
</TabItem>
'@
$FileTab = [Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($fileMarkup))
[void]$window.FindName('Tabs').Items.Add($FileTab)
$FileTab.FindName('AddFiles').Add_Click({
    $dialog = [Microsoft.Win32.OpenFileDialog]::new()
    $dialog.Title = '选择常用文件'
    $dialog.Multiselect = $true
    $dialog.DereferenceLinks = $false
    if ($dialog.ShowDialog($window)) { Add-FileLinks $dialog.FileNames }
})
$FileTab.FindName('AddFolder').Add_Click({
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = [Windows.Forms.FolderBrowserDialog]::new()
    try {
        $dialog.Description = '选择常用文件夹'
        $dialog.ShowNewFolderButton = $false
        if ($dialog.ShowDialog() -eq 'OK') { Add-FileLinks $dialog.SelectedPath }
    } finally { $dialog.Dispose() }
})
$FileTab.FindName('FileArea').Add_PreviewDragOver({
    param($sender, $e)
    $e.Effects = Get-FileDropEffect $e
    $e.Handled = $true
})
$FileTab.FindName('FileArea').Add_PreviewDrop({
    param($sender, $e)
    $e.Handled = $true
    $e.Effects = Get-FileDropEffect $e
    if ($e.Effects -ne 'None') {
        Add-FileLinks ($e.Data.GetData([Windows.DataFormats]::FileDrop))
    }
})
Render-FileLinks
