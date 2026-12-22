param(
    [switch]$Scheduled,
    [ValidateSet('09:30', '16:30', '19:30', '20:30')]
    [string]$At = '16:30'
)

Add-Type -AssemblyName PresentationFramework
$root = $PSScriptRoot

function New-Reminder([string]$time = '16:30') {
    [xml]$layout = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="工作便签 · 进展提醒" Width="494" Height="254"
        WindowStartupLocation="CenterScreen" WindowStyle="None" ResizeMode="NoResize"
        Topmost="True" AllowsTransparency="True" Background="Transparent" FontFamily="Microsoft YaHei">
    <Window.Resources>
        <Style TargetType="Button">
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Foreground" Value="#30270D"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border Name="Surface" Background="{TemplateBinding Background}" CornerRadius="10"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Surface" Property="Opacity" Value="0.78"/></Trigger>
                            <Trigger Property="IsPressed" Value="True"><Setter TargetName="Surface" Property="Opacity" Value="0.62"/></Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Surface" Property="BorderBrush" Value="#B4820C"/><Setter TargetName="Surface" Property="BorderThickness" Value="1"/></Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>
    <Border CornerRadius="22" Background="#FFFDF6" BorderThickness="1" BorderBrush="#F2D984" Margin="14">
        <Border.Effect><DropShadowEffect BlurRadius="15" ShadowDepth="3" Opacity="0.22"/></Border.Effect>
        <Grid Margin="20">
            <Grid.ColumnDefinitions><ColumnDefinition Width="174"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <!-- The source is a 282 x 286 screenshot. Clip in its pixel coordinates before scaling. -->
            <Viewbox Width="174" Height="180" Stretch="Uniform">
                <Canvas Width="282" Height="286">
                    <Ellipse Canvas.Left="69" Canvas.Top="260" Width="112" Height="9" Fill="#117E5713"/>
                    <Image Name="Mascot" Width="282" Height="286" Stretch="Fill"
                           RenderOptions.BitmapScalingMode="HighQuality" AutomationProperties.Name="皮卡丘"
                           Clip="F1 M22,23 Q23,17 27,18 C52,26 74,40 92,60
                                 C110,51 137,51 153,60 Q206,39 237,46
                                 C218,64 192,71 168,73 Q174,91 175,118
                                 Q176,128 170,135 C169,147 173,155 174,172
                                 Q175,190 180,204 C185,226 184,246 166,256
                                 Q174,267 163,265 Q156,264 149,257
                                 Q124,241 100,257 Q91,268 80,264 L84,257
                                 C59,244 65,215 72,185 Q74,155 78,138
                                 C78,133 71,132 72,116 Q73,92 80,72
                                 Q42,53 22,23 Z
                                 M176,157 L201,153 L183,101
                                 Q230,88 281,83.5 L281,101 L264,136
                                 L218,133 L229,176 L192,172 L198,197
                                 L176,195 L175,186 L183,186 Z"/>
                </Canvas>
            </Viewbox>
            <StackPanel Grid.Column="1" Margin="22,0,0,0" VerticalAlignment="Center">
                <StackPanel Orientation="Horizontal">
                    <Path Data="M 8,0 L 0,10 L 5,10 L 3,17 L 13,6 L 8,6 Z" Fill="#EDA700" VerticalAlignment="Center"/>
                    <TextBlock Name="ReminderTime" Foreground="#846319" FontSize="13" FontWeight="Bold" Margin="7,0,0,0"/>
                </StackPanel>
                <TextBlock Name="Greeting" Text="林哥，&#x0a;目前的进展如何了？" TextWrapping="Wrap" Width="220"
                           HorizontalAlignment="Left" FontWeight="Bold" FontSize="22" LineHeight="34" Foreground="#2C281B" Margin="0,12,0,18"/>
                <StackPanel Orientation="Horizontal">
                    <Button Name="Go" Content="更新今日事项" FontWeight="Bold" Background="#FFD539" Width="122" Height="38"/>
                    <Button Content="先关闭" IsCancel="True" Background="#F5F0DE" Width="72" Margin="9,0,0,0"/>
                </StackPanel>
            </StackPanel>
        </Grid>
    </Border>
</Window>
'@
    $card = [Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($layout))
    $card.FindName('ReminderTime').Text = "$time   ·   今日事项"
    if ($time -eq '09:30') {
        $card.Title = '工作便签 · 早间安排'
        $card.FindName('Greeting').Text = "林哥，`n开始一天的安排了"
        $card.FindName('Go').Content = '安排今日事项'
    }
    $card.FindName('Mascot').Source = [Windows.Media.Imaging.BitmapImage]::new([Uri](Join-Path $root 'pikachu.png'))
    $card.FindName('Go').Add_Click({ param($sender, $e)
        Start-Process -FilePath "$PSHOME\powershell.exe" -WindowStyle Hidden -ArgumentList (
            '-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File "' + (Join-Path $root 'work-notes.ps1') + '"')
        [Windows.Window]::GetWindow($sender).DialogResult = $true
    })
    $card.Add_MouseLeftButtonDown({ param($sender, $e) $sender.DragMove() })
    return $card
}

function Get-ActiveReminderTime([datetime]$now) {
    if ($now.TimeOfDay -ge [TimeSpan]::Parse('20:30')) { return '20:30' }
    if ($now.TimeOfDay -ge [TimeSpan]::Parse('19:30')) { return '19:30' }
    if ($now.TimeOfDay -ge [TimeSpan]::Parse('16:30')) { return '16:30' }
    if ($now.TimeOfDay -ge [TimeSpan]::Parse('09:30')) { return '09:30' }
}

# A late wake-up should only show the most recent reminder for today.
if ($Scheduled -and (Get-ActiveReminderTime (Get-Date)) -ne $At) { return }
$card = New-Reminder $At
if ($Scheduled) {
    $expires = [Windows.Threading.DispatcherTimer]::new()
    $expires.Interval = [TimeSpan]::FromSeconds(15)
    $expires.Add_Tick({
        if ((Get-ActiveReminderTime (Get-Date)) -ne $At) { $card.Close() }
    })
    $expires.Start()
}
try {
    [void]$card.ShowDialog()
} finally {
    if ($Scheduled) { $expires.Stop() }
}
