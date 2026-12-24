# 雾蓝晴空 · window header. The four clips share one decoded 282 × 286 bitmap.
$skyHeader = @'
<Grid x:Name="Sky" Height="125" ClipToBounds="True">
    <Grid.Background>
        <LinearGradientBrush StartPoint="0,0" EndPoint="0.8,1">
            <GradientStop Color="#BBDDFF" Offset="0"/>
            <GradientStop Color="#E3F3FF" Offset="1"/>
        </LinearGradientBrush>
    </Grid.Background>
    <Viewbox Stretch="Fill" IsHitTestVisible="False">
        <Canvas Width="480" Height="128">
            <Path Fill="#F8FBFF" Opacity=".63" Data="M0 65q16-16 32 2c8-27 45-29 54-3q25-7 32 21H0Zm282-17q11-14 28-12 11-18 28-7 8 0 17 11l10 8Z"/>
            <Path Fill="#F8FBFF" Opacity=".7" Data="M300 125q12-42 51-33 7-30 43-23 22-27 54-8 14-20 32-20v87Z"/>
            <Path Fill="#D0E7FC" Data="M0 103q34-13 70-1c45 19 99 3 155 13 110 14 147-28 255-15v28H0Z"/>
            <Path Fill="#F8FBFF" Data="M0 112q20-20 55-11t82 8c71-8 135 25 207 6s95-3 136-27v40H0Z"/>
        </Canvas>
    </Viewbox>
    <Viewbox x:Name="Flight" Width="206" HorizontalAlignment="Right" VerticalAlignment="Center" IsHitTestVisible="False">
        <Canvas Width="206" Height="128">
            <Canvas Canvas.Left="-274">
                <Ellipse Canvas.Left="361" Canvas.Top="19" Width="78" Height="78" Fill="#FFF3BF" Opacity=".33"/>
                <Ellipse Canvas.Left="371" Canvas.Top="29" Width="58" Height="58" Fill="#FFF6D1"/>
                <Path x:Name="Trail" Stroke="#628ABD" StrokeThickness="1.45" StrokeDashArray="2 3.5" StrokeDashCap="Round"
                      Data="M282 105 C314 101 346 80 331 68 C318 58 313 80 329 82 Q351 86 382 66"/>
                <Path x:Name="Birds" Stroke="#628ABD" StrokeThickness="1.55" StrokeStartLineCap="Round" StrokeEndLineCap="Round"
                      Data="M295 23q6-1 8 3 1-6 8-7m5 9q4-1 5 1 1-4 6-5"/>
                <Canvas x:Name="Plane" Canvas.Top="11" Canvas.Left="-5">
                    <Canvas.RenderTransform><TranslateTransform/></Canvas.RenderTransform>
                    <Path Data="m367 48 75-22-37 51-11-19-16 9 2-12Z" Fill="#FAFFFF" Stroke="#749FCF" StrokeThickness=".9" StrokeLineJoin="Round"/>
                    <Path Data="m380 55 62-29-48 32-16 9Z" Fill="#80B0E0"/>
                    <Path Data="m394 58 48-32-37 51Z" Fill="#B7D6FF"/>
                    <Path Data="m394 58-16 9 21-4Z" Fill="#5086C1"/>
                </Canvas>
                <Path Fill="White" Data="M357 28l1 5 5 1-5 1-1 5-1-5-5-1 5-1Z M446 70l2 7 7 2-7 2-2 7-2-7-7-2 7-2Z"/>
            </Canvas>
        </Canvas>
    </Viewbox>
    <Viewbox x:Name="Welcome" HorizontalAlignment="Left" StretchDirection="DownOnly" Margin="6,0,14,5">
        <Grid Width="290" Height="106">
            <Button x:Name="PikaButton" Width="96" Height="94" Margin="5,0,0,0" HorizontalAlignment="Left"
                    AutomationProperties.Name="戳戳皮卡丘" ToolTip="戳戳皮卡丘，看看还剩几件事" Cursor="Hand">
                <Button.Template>
                    <ControlTemplate TargetType="Button"><Border Background="Transparent"><ContentPresenter/></Border></ControlTemplate>
                </Button.Template>
                <Viewbox>
                    <Canvas Width="325" Height="310" RenderOptions.BitmapScalingMode="HighQuality">
                        <Ellipse x:Name="PikaShadow" Canvas.Left="75" Canvas.Top="270" Width="152" Height="22" Fill="#6F4B18" Opacity=".14"/>
                        <Canvas x:Name="Pika" Canvas.Left="24" Canvas.Top="14">
                            <Canvas.RenderTransform><TranslateTransform/></Canvas.RenderTransform>
                            <Image x:Name="Tail" Width="282" Height="286" Clip="M177 158L202 153L184 102Q230 89 280 84L280 101L263 135L217 132L228 175L191 171L197 196L176 194L175 186L183 186Z">
                                <Image.RenderTransform><RotateTransform CenterX="183" CenterY="177"/></Image.RenderTransform>
                            </Image>
                            <Image x:Name="LeftEar" Width="282" Height="286" Clip="M23 23Q23 18 28 19C52 26 74 41 93 61L99 72L82 76Q43 54 23 23Z">
                                <Image.RenderTransform><RotateTransform CenterX="86" CenterY="66"/></Image.RenderTransform>
                            </Image>
                            <Image x:Name="RightEar" Width="282" Height="286" Clip="M150 62Q205 40 236 46Q211 67 166 73L154 74Z">
                                <Image.RenderTransform><RotateTransform CenterX="160" CenterY="67"/></Image.RenderTransform>
                            </Image>
                            <Image x:Name="PikaBody" Width="282" Height="286" Clip="M80 73Q87 64 93 61C110 52 136 52 152 61L167 73Q173 92 175 118Q176 128 170 135C169 147 173 155 174 172Q175 190 180 204C185 226 184 246 166 256Q174 266 163 264Q156 264 149 257Q124 241 100 257Q91 267 80 263L84 257C59 244 66 215 73 185Q74 155 78 138C78 133 72 132 73 116Q74 92 80 73Z"/>
                            <Canvas x:Name="Blush" Opacity="0">
                                <Ellipse Width="30" Height="30" Fill="#FF6941" Canvas.Left="66" Canvas.Top="106"/>
                                <Ellipse Width="30" Height="30" Fill="#FF6941" Canvas.Left="151" Canvas.Top="106"/>
                            </Canvas>
                        </Canvas>
                        <Path Fill="#FFB127" Data="M51 97l4 13 13 4-13 4-4 13-4-13-13-4 13-4Z M268 213l3 11 11 3-11 3-3 11-3-11-11-3 11-3Z"/>
                        <Canvas x:Name="Sparks" Opacity="0">
                            <Canvas.RenderTransform><ScaleTransform CenterX="151" CenterY="143"/></Canvas.RenderTransform>
                            <Path Fill="#FFA50C" Data="M14 47l-22 32h14l-5 19 26-34H13l8-17Z M292 4l-22 32h14l-5 19 26-34h-14l8-17Z"/>
                            <Path Fill="#3876D2" Data="M24 181l5 15 15 5-15 5-5 15-5-15-15-5 15-5Z M302 166l4 14 14 4-14 4-4 14-4-14-14-4 14-4Z"/>
                        </Canvas>
                    </Canvas>
                </Viewbox>
            </Button>
            <StackPanel Margin="106,5,0,0" VerticalAlignment="Center">
                <TextBlock x:Name="Greeting" FontSize="21" FontWeight="Bold" Foreground="#1D2F4A"/>
                <StackPanel Orientation="Horizontal" Margin="-5,5,0,0">
                    <Button x:Name="PrevDay" ToolTip="前一天" Style="{StaticResource SkyButton}" Width="21">
                        <Path Data="M6 0L1 5 6 10" Stroke="#475F82" StrokeThickness="1.6" StrokeLineJoin="Round"/>
                    </Button>
                    <Button x:Name="TodayBtn" ToolTip="回到今天" Style="{StaticResource SkyButton}" Padding="2,0">
                        <StackPanel Orientation="Horizontal">
                            <Path Stroke="#475F82" StrokeThickness="1.4" StrokeLineJoin="Round" VerticalAlignment="Center"
                                  Data="M1 3 H14 V15 H1 Z M4 1V5 M11 1V5 M1 7H14 M4 10H6 M9 10H11"/>
                            <TextBlock x:Name="DateText" VerticalAlignment="Center" FontSize="13" Foreground="#3C5475" Margin="6,0,0,0"/>
                        </StackPanel>
                    </Button>
                    <Button x:Name="NextDay" ToolTip="后一天" Style="{StaticResource SkyButton}" Width="21">
                        <Path Data="M1 0L6 5 1 10" Stroke="#475F82" StrokeThickness="1.6" StrokeLineJoin="Round"/>
                    </Button>
                </StackPanel>
            </StackPanel>
        </Grid>
    </Viewbox>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,7,8,0">
        <Button x:Name="Pin" Style="{StaticResource SkyButton}" Background="#CCFFFFFF" ToolTip="取消置顶" Width="27">
            <Path x:Name="PinIcon" Stroke="#3269CD" Fill="#3269CD" StrokeThickness="1.35" StrokeLineJoin="Round"
                  Data="M6 1L15 10 12 10 8 13 8 16 0 8 3 8 6 4Z M4 12L0 16"/>
        </Button>
        <Button x:Name="Minimize" Style="{StaticResource SkyButton}" Width="27" ToolTip="最小化">
            <Path Data="M0 0H11" Stroke="#425E84" StrokeThickness="1.45"/>
        </Button>
        <Button x:Name="CloseNotes" Style="{StaticResource SkyButton}" Width="27" ToolTip="关闭">
            <Path Data="M0 0L10 10 M0 10L10 0" Stroke="#425E84" StrokeThickness="1.45"/>
        </Button>
    </StackPanel>
</Grid>
'@

# Each timeline runs on WPF's animation clock and returns to its base value.
# Repeated clicks replace existing clocks, so no timers or particle controls accumulate.
function Start-SkyMotion($target, $property, [int]$ms, [double[]]$values, [double[]]$offsets, [int]$delay = 0) {
    $animation = [Windows.Media.Animation.DoubleAnimationUsingKeyFrames]::new()
    $animation.BeginTime = [timespan]::FromMilliseconds($delay)
    $animation.FillBehavior = 'Stop'
    $curve = [Windows.Media.Animation.KeySpline]::new(.35, 0, .26, 1)
    for ($i = 0; $i -lt $values.Count; $i++) {
        $step = if ($offsets) { $offsets[$i] } else { $i / ($values.Count - 1) }
        $at = [Windows.Media.Animation.KeyTime]::FromTimeSpan([timespan]::FromMilliseconds($ms * $step))
        [void]$animation.KeyFrames.Add([Windows.Media.Animation.SplineDoubleKeyFrame]::new($values[$i], $at, $curve))
    }
    $target.BeginAnimation($property, $animation)
}

function Show-PikaReaction([switch]$Celebrate) {
    if (-not [Windows.SystemParameters]::ClientAreaAnimation) { return }
    $angle = [Windows.Media.RotateTransform]::AngleProperty
    $opacity = [Windows.UIElement]::OpacityProperty
    $up = [Windows.Media.TranslateTransform]::YProperty
    Start-SkyMotion $sky.LeftEar.RenderTransform $angle 540 @(0,-14,10,-5,0)
    Start-SkyMotion $sky.RightEar.RenderTransform $angle 540 @(0,18,-11,6,0) $null 56
    Start-SkyMotion $sky.Tail.RenderTransform $angle 710 @(0,10,-17,13,-9,5,0)
    Start-SkyMotion $sky.Blush $opacity 730 @(0,.65,0)
    if (-not $Celebrate) { return }

    Start-SkyMotion $sky.Pika.RenderTransform $up 680 @(0,2,-38,0,-5,0) @(0,.16,.48,.78,.89,1)
    Start-SkyMotion $sky.PikaShadow $opacity 640 @(.14,.05,.14)
    Start-SkyMotion $sky.Sparks $opacity 730 @(0,1,1,0) @(0,.25,.55,1)
    Start-SkyMotion $sky.Sparks.RenderTransform ([Windows.Media.ScaleTransform]::ScaleXProperty) 730 @(.32,.92,1.13)
    Start-SkyMotion $sky.Sparks.RenderTransform ([Windows.Media.ScaleTransform]::ScaleYProperty) 730 @(.32,.92,1.13)

    $flight = @(0,.42,.43,1)
    Start-SkyMotion $sky.Plane.RenderTransform ([Windows.Media.TranslateTransform]::XProperty) 1000 @(0,90,-80,0) $flight
    Start-SkyMotion $sky.Plane.RenderTransform $up 1000 @(0,-50,32,0) $flight
    Start-SkyMotion $sky.Plane $opacity 1000 @(1,0,0,1) $flight
}

function Update-SkyDate {
    $now = [datetime]::Now
    $daily = $taskTabs.SelectedIndex -eq 0
    $date = if ($daily) { [datetime]::ParseExact($script:currentDate, 'yyyy-MM-dd', $null) } else { $now.Date }
    $salute = if ($now.Hour -lt 12) { '早上好' } elseif ($now.Hour -lt 18) { '下午好' } else { '晚上好' }
    $sky.Greeting.Text = if ($date -eq $now.Date) { "林哥，$salute" } else { $date.ToString('yyyy年M月d日') }
    $DateText.Text = $date.ToString('M月d日 · dddd', [Globalization.CultureInfo]::GetCultureInfo('zh-CN'))
    $TodayBtn.ToolTip = $date.ToString('yyyy-MM-dd') + ' · 点击回到今天'
    if ($date -ne $now.Date) {
        $DateText.Text = $date.ToString('dddd', [Globalization.CultureInfo]::GetCultureInfo('zh-CN')) + ' · 回到今天'
    }
    $PrevDay.Visibility = $NextDay.Visibility = if ($daily) { 'Visible' } else { 'Collapsed' }
    $sky.Hour = $now.Hour
}

function Initialize-Sky {
    $script:sky = @{}
    foreach ($name in 'PikaButton','LeftEar','RightEar','Tail','PikaBody','Pika','PikaShadow','Blush',
                         'Sparks','Plane','Trail','Birds','Flight','Welcome','Pin','PinIcon','Greeting') {
        $sky[$name] = $window.FindName($name)
    }
    $bitmap = [Windows.Media.Imaging.BitmapImage]::new()
    $bitmap.BeginInit()
    $bitmap.CacheOption = 'OnLoad'
    $bitmap.UriSource = [uri](Join-Path $scriptDir 'pikachu.png')
    $bitmap.EndInit()
    $bitmap.Freeze()
    foreach ($part in $sky.LeftEar,$sky.RightEar,$sky.Tail,$sky.PikaBody) { $part.Source = $bitmap }
    foreach ($part in $sky.LeftEar,$sky.RightEar,$sky.Tail,$sky.Pika,$sky.Sparks,$sky.Plane) {
        if ($part.RenderTransform.IsFrozen) { $part.RenderTransform = $part.RenderTransform.Clone() }
    }

    # Leave the date and its navigation buttons clear of the flight path in a narrow window.
    $window.FindName('Sky').Add_SizeChanged({
        param($sender, $e)
        $width = $e.NewSize.Width
        $flight = [math]::Max(106.0, [math]::Min(206.0, $width - 272))
        $sky.Flight.Width = $flight
        $sky.Welcome.MaxWidth = [math]::Max(1.0, $width - 10 - .53 * $flight)
        $sky.Trail.Visibility = $sky.Birds.Visibility = if ($flight -lt 172) { 'Collapsed' } else { 'Visible' }
    })

    $sky.PikaButton.Add_MouseEnter({ Show-PikaReaction })
    $sky.PikaButton.Add_Click({
        Show-PikaReaction -Celebrate
        if ($taskTabs.SelectedItem -eq $FileTab) {
            Show-Notice '林哥，资料都在这里！'
            return
        }
        if ($taskTabs.SelectedItem -eq $cycleTab -or ($taskTabs.SelectedIndex -eq 0 -and $script:currentDate -eq $script:calendarDay)) {
            $hint = Get-CycleHint
            if ($hint) { Show-Notice $hint; return }
        }
        $key = @($script:currentDate, $script:currentDate, $TodoKey, $OngoingKey)[$taskTabs.SelectedIndex]
        $items = Get-List $key
        $left = @($items | Where-Object { -not (Test-TaskFullyDone $_) -and -not $_.carry.to }).Count
        if ($left) { Show-Notice "林哥，还有 $left 件，加油！" }
        elseif ($items.Count -eq 0) { Show-Notice '林哥，从第一件小事开始吧！' }
        elseif ((Get-HiddenTaskCount $items) -eq $items.Count) { Show-Notice '林哥，都搞定啦！' }
        else { Show-Notice '林哥，未完成的事项已顺延。' }
    })

    $sky.Pin.Add_Click({
        $window.Topmost = -not $window.Topmost
        $sky.PinIcon.Fill = if ($window.Topmost) { '#3269CD' } else { 'Transparent' }
        $sky.Pin.ToolTip = if ($window.Topmost) { '取消置顶' } else { '窗口置顶' }
    })
    $window.FindName('CloseNotes').Add_Click({ $window.Close() })
    $window.FindName('Minimize').Add_Click({ $window.WindowState = 'Minimized' })
    $window.FindName('Sky').Add_MouseLeftButtonDown({
        param($sender, $e)
        if ($e.ClickCount -eq 2) {
            $window.WindowState = if ($window.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' }
        } elseif ($e.LeftButton -eq 'Pressed') {
            $window.DragMove()
        }
    })
    $taskTabs.Add_SelectionChanged({ param($sender, $e) if ($sender -eq $e.OriginalSource) { Update-SkyDate } })
}
