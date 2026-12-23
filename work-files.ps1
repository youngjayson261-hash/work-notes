# 常用文件保存本机路径和分类。渲染列表、查看进展时不访问目标磁盘。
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

# 文件按领域和资料类别分组，保存和移动的都只是路径引用。
$FileKinds = @('关键数据','关键设计','其他资料')
$Unassigned = '未分类'
if (!$global:notes.ContainsKey('_fileDomains')) { $global:notes['_fileDomains'] = @('动态投机') }
foreach ($link in $global:notes['_files']) {
    if (!$link.domain) { Add-Member -InputObject $link -NotePropertyName domain -NotePropertyValue $Unassigned -Force }
    if ($link.kind -notin $FileKinds) { Add-Member -InputObject $link -NotePropertyName kind -NotePropertyValue $FileKinds[-1] -Force }
    if ($link.domain -ne $Unassigned -and $link.domain -notin $global:notes['_fileDomains']) {
        $global:notes['_fileDomains'] += $link.domain
    }
}

function Save-FileLinks([array]$links, [string[]]$domains, [string]$selectDomain) {
    $pending = $global:notes.Clone()
    $pending['_files'] = @($links)
    if ($PSBoundParameters.ContainsKey('domains')) { $pending['_fileDomains'] = @($domains) }
    try {
        Save-Notes -Data $pending
    } catch {
        Show-FileNotice "常用文件未能保存。$([Environment]::NewLine)$($_.Exception.Message)"
        return $false
    }
    $global:notes = $pending
    if ($selectDomain) { Set-FileFilters $selectDomain }
    Render-FileLinks
    return $true
}

function Set-FileFilters([string]$domain) {
    $script:refreshFiles = $true
    try {
        $FileDomainBox.ItemsSource = @('全部领域') + $global:notes['_fileDomains'] + $Unassigned
        $FileDomainBox.SelectedItem = $domain
        $FileKindBox.SelectedIndex = 0
    } finally { $script:refreshFiles = $false }
}

function Edit-FileDomain([string]$oldName, [string]$name) {
    $names = $global:notes['_fileDomains']
    $name = $name.Trim()
    if ($oldName -and $oldName -notin $names) { return }
    if (!$oldName -and !$name) { return }
    if ($name -and ($name -in @('全部领域',$Unassigned) -or ($name -ne $oldName -and $name -in $names))) {
        Show-FileNotice '这个领域名称已被使用，请换一个。'
        return
    }
    $next = if ($name) { $name } else { $Unassigned }
    $domains = @(foreach ($current in $names) {
        if ($current -ne $oldName) { $current } elseif ($name) { $name }
    })
    if (!$oldName) { $domains += $name }
    $links = @(foreach ($link in $global:notes['_files']) {
        if ($oldName -and $link.domain -eq $oldName) {
            $copy = $link.PSObject.Copy()
            $copy.domain = $next
            $copy
        } else { $link }
    })
    [void](Save-FileLinks $links $domains $next)
}

function Add-GroupMenu($menu, $link, $label, $field, $choices) {
    $parent = [Windows.Controls.MenuItem]::new()
    $parent.Header = $label
    foreach ($choice in $choices) {
        $option = [Windows.Controls.MenuItem]::new()
        $option.Header = $choice
        $option.IsChecked = $link.$field -eq $choice
        $option.Tag = @{ Path = $link.path; Field = $field; Value = $choice }
        $option.Add_Click({
            param($sender, $e)
            $change = $sender.Tag
            $key = $change.Field
            $links = @(foreach ($item in $global:notes['_files']) {
                if ($item.path -eq $change.Path) {
                    $copy = $item.PSObject.Copy()
                    $copy.$key = $change.Value
                    $copy
                } else { $item }
            })
            if (Save-FileLinks $links) { $FileTab.FindName('FileStatus').Text = "已归入「$($change.Value)」" }
        })
        [void]$parent.Items.Add($option)
    }
    [void]$menu.Items.Add($parent)
}

function Add-FileLinks([string[]]$paths, [switch]$FromProgress) {
    $domain = if ($FileDomainBox.SelectedIndex -gt 0) { $FileDomainBox.SelectedItem } else { $Unassigned }
    $kind = if ($FileKindBox.SelectedIndex -gt 0) { $FileKindBox.SelectedItem } else { $FileKinds[-1] }
    $existing = @{}
    foreach ($link in $global:notes['_files']) { $existing[$link.path] = $link }
    $new = [Collections.ArrayList]::new()
    $missing = @()
    foreach ($path in $paths) {
        $link = Resolve-NotePath $path -FromProgress:$FromProgress
        if (!$link) { $missing += $path; continue }
        if (!$existing.ContainsKey($link.path)) {
            Add-Member -InputObject $link -NotePropertyName domain -NotePropertyValue $domain
            Add-Member -InputObject $link -NotePropertyName kind -NotePropertyValue $kind
            $existing[$link.path] = $link
            [void]$new.Add($link)
        }
    }
    if ($missing.Count) { Show-FileNotice ("未找到以下路径，请检查文件位置。" + [Environment]::NewLine + ($missing -join [Environment]::NewLine)) }
    if ($new.Count) {
        $links = @($new) + @(foreach ($link in $global:notes['_files']) { $link })
        if (!(Save-FileLinks $links)) { return }
        $FileTab.FindName('FileStatus').Text = "已添加 $($new.Count) 项 · $domain / $kind"
        $FileTab.FindName('FileScroll').ScrollToTop()
    } elseif ($missing.Count) { return }
    else {
        Set-FileFilters $existing[$link.path].domain
        Render-FileLinks
        $FileTab.FindName('FileStatus').Text = '已在常用文件中'
    }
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
    $FileTab.FindName('ManageDomain').IsEnabled = $FileDomainBox.SelectedItem -in $global:notes['_fileDomains']
    $FileTab.FindName('FileStatus').Text = '点名称打开，右键可修改显示名或调整分类。'
    $domains = if ($FileDomainBox.SelectedIndex -gt 0) { $FileDomainBox.SelectedItem } else { @($global:notes['_fileDomains']) + $Unassigned }
    $kinds = if ($FileKindBox.SelectedIndex -gt 0) { $FileKindBox.SelectedItem } else { $FileKinds }
    foreach ($domain in $domains) {
        foreach ($kind in $kinds) {
            $group = @($global:notes['_files'] | Where-Object { $_.domain -eq $domain -and $_.kind -eq $kind })
            if (!$group.Count) { continue }
            $heading = if ($FileDomainBox.SelectedIndex -eq 0) { "$domain  /  $kind" } else { $kind }
            foreach ($link in $group) {
                $row = New-FileRow $link
                if ($heading) {
                    $title = $row.FindName('GroupTitle')
                    $title.Text = "$heading  ·  $($group.Count)"
                    $title.Visibility = 'Visible'
                    $heading = ''
                }
                [void]$list.Children.Add($row)
            }
        }
    }
    $FileTab.FindName('EmptyHint').Visibility = if ($list.Children.Count) { 'Collapsed' } else { 'Visible' }
    $FileTab.FindName('FileCount').Text = "共 $($list.Children.Count) 项"
}

function Set-FileDisplayName([string]$path, [string]$displayName) {
    $links = @(foreach ($item in $global:notes['_files']) {
        if ($item.path -ne $path) { $item; continue }
        $copy = $item.PSObject.Copy()
        if ($displayName) {
            Add-Member -InputObject $copy -NotePropertyName displayName -NotePropertyValue $displayName -Force
        } else {
            $copy.PSObject.Properties.Remove('displayName')
        }
        $copy
    })
    if (Save-FileLinks $links) {
        $FileTab.FindName('FileStatus').Text = if ($displayName) { '已更新显示名，原文件名不变' } else { '已恢复原名' }
    }
}

function New-FileRow($link) {
    $path = $link.path
    $originalName = [IO.Path]::GetFileName($path)
    if (!$originalName) { $originalName = $path }
    $name = if ($link.displayName) { $link.displayName } else { $originalName }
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
    $rename = [Windows.Controls.MenuItem]::new()
    $rename.Header = '重命名（仅显示）'
    $rename.Tag = @{ Path = $path; Name = $name; Original = $originalName }
    $rename.Add_Click({
        param($sender, $e)
        $target = $sender.Tag
        $value = Show-InputDialog '修改显示名' '仅修改常用文件中的显示名，原文件名不变。' $target.Name
        if (!$value -or $value -ceq $target.Name) { return }
        if ($value -ceq $target.Original) { $value = '' }
        Set-FileDisplayName $target.Path $value
    })
    [void]$menu.Items.Add($rename)
    if ($link.displayName) {
        $restore = [Windows.Controls.MenuItem]::new()
        $restore.Header = '恢复原名'
        $restore.Tag = $path
        $restore.Add_Click({ param($sender, $e) Set-FileDisplayName $sender.Tag '' })
        [void]$menu.Items.Add($restore)
    }
    [void]$menu.Items.Add([Windows.Controls.Separator]::new())
    Add-GroupMenu $menu $link '移到领域' 'domain' (@($global:notes['_fileDomains']) + $Unassigned)
    Add-GroupMenu $menu $link '资料类别' 'kind' $FileKinds
    [void]$menu.Items.Add([Windows.Controls.Separator]::new())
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
    return $row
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
            <Setter Property="Foreground" Value="#3269CD"/>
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
            <Border BorderBrush="#E6EDF7" BorderThickness="0,0,0,1" Padding="0,3">
                <DockPanel>
                    <TextBlock Name="GroupTitle" DockPanel.Dock="Top" Visibility="Collapsed" Margin="4,5,3,4"
                               TextWrapping="Wrap" Foreground="#3269CD" FontSize="12" FontWeight="Bold"/>
                    <Button Name="More" DockPanel.Dock="Right" Content="•••" Width="34" Height="28" ToolTip="修改显示名、调整分类、复制路径或移出常用"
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
                                <TextBlock Name="Title" FontSize="13" FontWeight="Bold" Foreground="#1D2F4A" TextTrimming="CharacterEllipsis"/>
                                <TextBlock Name="Location" Margin="0,3,0,0" FontSize="11.5" Foreground="#627B9C" TextTrimming="CharacterEllipsis"/>
                            </StackPanel>
                        </DockPanel>
                    </Button>
                </DockPanel>
            </Border>
        </DataTemplate>
    </TabItem.Resources>
    <Grid Name="FileArea" Margin="16,14,16,12" Background="#FFFFFF" AllowDrop="True">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <StackPanel>
        <Grid Margin="0,0,0,7">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <ComboBox Name="DomainBox" Padding="5,4" VerticalContentAlignment="Center" AutomationProperties.Name="领域"/>
            <ComboBox Grid.Column="1" Name="KindBox" Margin="6,0" Padding="4,4" AutomationProperties.Name="资料类别"/>
            <Button Grid.Column="2" Name="NewDomain" Content="＋领域" Padding="6,3" Background="#EDF4FF" BorderBrush="#CBDCF4" ToolTip="新建领域"/>
            <Button Grid.Column="3" Name="ManageDomain" Content="•••" Margin="4,0,0,0" Padding="4,3" ToolTip="重命名或移除所选领域" AutomationProperties.Name="管理领域"/>
        </Grid>
        <DockPanel Margin="0,0,0,9">
            <Button Name="AddFiles" Content="添加文件" Height="30" Padding="12,0" Background="#D9E9FF" BorderBrush="#CBDCF4"/>
            <Button Name="AddFolder" Content="添加文件夹" Height="30" Padding="12,0" Margin="7,0" Background="#EDF4FF" BorderBrush="#CBDCF4"/>
            <TextBlock Name="FileCount" HorizontalAlignment="Right" VerticalAlignment="Center" Foreground="#596F8D"/>
        </DockPanel>
        </StackPanel>
        <Border Grid.Row="1" Name="DropZone" BorderBrush="#DCE7F6" BorderThickness="1" CornerRadius="6" Background="White" Padding="7,4">
            <Grid>
                <ScrollViewer Name="FileScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                    <StackPanel Name="FileList"/>
                </ScrollViewer>
                <StackPanel Name="EmptyHint" VerticalAlignment="Center" HorizontalAlignment="Center" IsHitTestVisible="False">
                    <Path HorizontalAlignment="Center" Stroke="#B58129" StrokeThickness="1.6" Fill="#FFE093"
                          Data="M2,6 Q2,3 5,3 H17 L22,9 H41 Q44,9 44,12 V33 Q44,36 41,36 H5 Q2,36 2,33 Z M2,14 H44"/>
                    <TextBlock Margin="0,14,0,6" HorizontalAlignment="Center" Foreground="#1D2F4A" Text="拖入文件或文件夹"/>
                    <TextBlock HorizontalAlignment="Center" Foreground="#627B9C" FontWeight="Normal" Text="先选领域和类别，再添加资料"/>
                </StackPanel>
            </Grid>
        </Border>
        <TextBlock Name="FileStatus" Grid.Row="2" Margin="2,9,0,1" Foreground="#627B9C" FontSize="12"
                   FontWeight="Normal" TextWrapping="Wrap" Text="点击名称打开，右键可复制路径或移出常用。"/>
    </Grid>
</TabItem>
'@
$FileTab = [Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($fileMarkup))
[void]$window.FindName('Tabs').Items.Add($FileTab)
$FileDomainBox = $FileTab.FindName('DomainBox')
$FileKindBox = $FileTab.FindName('KindBox')
$FileKindBox.ItemsSource = @('全部类别') + $FileKinds
Set-FileFilters '全部领域'
$onFileFilter = {
    if (!$script:refreshFiles) {
        Render-FileLinks
        $FileTab.FindName('FileScroll').ScrollToTop()
    }
}
$FileDomainBox.Add_SelectionChanged($onFileFilter)
$FileKindBox.Add_SelectionChanged($onFileFilter)
$FileTab.FindName('NewDomain').Add_Click({
    $name = Show-InputDialog '新建领域' '领域名称'
    if ($name) { Edit-FileDomain '' $name }
})
$manage = $FileTab.FindName('ManageDomain')
$manage.ContextMenu = [Windows.Controls.ContextMenu]::new()
$rename = [Windows.Controls.MenuItem]::new()
$rename.Header = '重命名领域'
$rename.Add_Click({
    $current = $FileDomainBox.SelectedItem
    $name = Show-InputDialog '重命名领域' '领域名称' $current
    if ($name) { Edit-FileDomain $current $name }
})
$delete = [Windows.Controls.MenuItem]::new()
$delete.Header = '移除领域'
$delete.Add_Click({
    $current = $FileDomainBox.SelectedItem
    $question = "移除「$current」？其中的资料会归入「未分类」，原文件保持不变。"
    if ([Windows.MessageBox]::Show($window, $question, '移除领域', 'YesNo', 'Question', 'No') -eq 'Yes') {
        Edit-FileDomain $current ''
    }
})
[void]$manage.ContextMenu.Items.Add($rename)
[void]$manage.ContextMenu.Items.Add($delete)
$manage.Add_Click({
    param($sender, $e)
    $sender.ContextMenu.PlacementTarget = $sender
    $sender.ContextMenu.IsOpen = $true
})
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
