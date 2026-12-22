param([switch]$Scheduled)

Add-Type -AssemblyName PresentationFramework
$root = $PSScriptRoot

function New-Reminder {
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
            <Viewbox Width="174" Height="180" Stretch="Uniform">
                <Canvas Width="262" Height="269">
                    <Canvas.Clip><RectangleGeometry Rect="0,0,262,269" RadiusX="24" RadiusY="24"/></Canvas.Clip>
                    <Image Name="Mascot" Canvas.Left="-20" Canvas.Top="-11" Width="282" Height="286" Stretch="Fill"
                           RenderOptions.BitmapScalingMode="HighQuality" AutomationProperties.Name="皮卡丘"/>
                </Canvas>
            </Viewbox>
            <StackPanel Grid.Column="1" Margin="22,0,0,0" VerticalAlignment="Center">
                <StackPanel Orientation="Horizontal">
                    <Path Data="M 8,0 L 0,10 L 5,10 L 3,17 L 13,6 L 8,6 Z" Fill="#EDA700" VerticalAlignment="Center"/>
                    <TextBlock Text="16:30   ·   今日事项" Foreground="#846319" FontSize="13" FontWeight="Bold" Margin="7,0,0,0"/>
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
    $card.FindName('Mascot').Source = [Windows.Media.Imaging.BitmapImage]::new([Uri](Join-Path $root 'pikachu.png'))
    $card.FindName('Go').Add_Click({ param($sender, $e)
        Start-Process -FilePath "$PSHOME\powershell.exe" -WindowStyle Hidden -ArgumentList (
            '-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File "' + (Join-Path $root 'work-notes.ps1') + '"')
        [Windows.Window]::GetWindow($sender).DialogResult = $true
    })
    $card.Add_MouseLeftButtonDown({ param($sender, $e) $sender.DragMove() })
    return $card
}

# Skip late runs from yesterday if the computer wakes before today's reminder.
if ($Scheduled -and (Get-Date).TimeOfDay -lt [TimeSpan]::FromMinutes(990)) { return }
[void](New-Reminder).ShowDialog()
