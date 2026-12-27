<#
.SYNOPSIS
    Car Reminders - MOT, road tax, insurance, service and the rest, for every car, in one list.

.DESCRIPTION
    PowerShell/WPF tool for keeping track of MOT, road tax, insurance and other car dates.

    Add each car (a name you know it by, the make and model, and the registration if you like),
    then the dates that matter: MOT, road tax, insurance, service, breakdown cover or anything else.
    The Coming up list shows what's overdue (red) and what's due soon (amber), with how many days
    are left. When one is done, click Done: it goes into the car's history with the date, cost and
    mileage, and the next date is worked out (an MOT done up to a month early keeps its date).
    It can check when you sign in to Windows and show anything due, and it can save every date to
    a calendar file (.ics) for a phone or Outlook. Links open the GOV.UK pages for the MOT and tax.

    Project layout (house style):
        <project>\Source\               the git repo (this script is in Source\src\)
        <project>\Source\assets\        icon (.ico) and logo (.png)
        <project>\Source\tools\         Make-Icon.ps1 and New-DemoData.ps1 (not part of the release)
        <project>\Builds\               "Car Reminders v<version>\" release folders, their zips and
                                        "Car Reminders.lnk", made by Build.cmd (no exe)
    Your cars and settings: %APPDATA%\Car Reminders (never in the repo or a release folder).

.PARAMETER Check
    The sign-in check: shows a small window only if something is overdue or due soon, else ends quietly.

.NOTES
    Author:    Jason Rhodes
    Copyright: (c) 2026 Jason Rhodes - MIT licence (see LICENSE)
    Version:   see $script:AppVersion below and CHANGELOG.md
    Runs in Windows PowerShell 5.1 on an STA thread (WPF needs it).
#>

#Requires -Version 5.1
[CmdletBinding()]
param([switch]$Check)

$ErrorActionPreference = 'Stop'

# The version lives here and in CHANGELOG.md; Build.cmd stops if they disagree.
# Two-digit minor: 1.00, 1.01 ... 1.10. The release folder is "Car Reminders v<version>".
$script:AppName     = 'Car Reminders'
$script:AppVersion  = '1.04'
$script:Description = 'PowerShell/WPF tool for keeping track of MOT, road tax, insurance and other car dates'
$script:Copyright   = 'Copyright (c) 2026 Jason Rhodes'
$script:RepoUrl     = 'https://github.com/jason4bury/Car-Reminders'
$script:IsPrivate   = $false   # private tools keep their data in <project>\Data, inside the vault
$script:AppId       = 'jason4bury.Car-Reminders'   # taskbar ID; the shortcut made by New-CarRemindersShortcut.ps1 uses the same one

# The app's one colour, fixed at build time (no colour setting in the app). Change it here only;
# the light and dark shades are worked out from it. tools\Make-Icon.ps1 -Colour draws the icon to match.
$script:AccentColour = '#475569'   # Slate (chosen by Jason at build time; no colour setting in the app)
if ($env:CR_PREVIEW_ACCENT -match '^#[0-9A-Fa-f]{6}$') { $script:AccentColour = $env:CR_PREVIEW_ACCENT }   # only for making colour previews

# ---------------------------------------------------------------------------
#  Where is everything? No exe: this script runs from Source\src\ (while
#  developing) or from a release folder, Builds\Car Reminders v<version>\ (or
#  wherever the release zip was unpacked), with assets\ beside it.
# ---------------------------------------------------------------------------
# WPF needs an STA thread. Started any other way, restart in Windows PowerShell with -STA.
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $relaunch = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', "`"$PSCommandPath`"")
    if ($Check) { $relaunch += '-Check' }
    Start-Process -FilePath $ps -ArgumentList $relaunch
    return
}

# One taskbar button with the tool's own icon (not PowerShell's), and pinning it pins the tool.
try {
    Add-Type -Namespace 'HomeTool' -Name 'Shell' -MemberDefinition '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string appId);'
    [void][HomeTool.Shell]::SetCurrentProcessExplicitAppUserModelID($script:AppId)
} catch { Write-Verbose "No taskbar ID: $($_.Exception.Message)" }

$script:ProgramDir = Split-Path -Parent $PSCommandPath
function Find-Beside([string]$Name) {
    <# A folder beside the script (release folder) or one up from it (Source\src while developing). #>
    $hit = @((Join-Path $script:ProgramDir $Name), (Join-Path (Split-Path -Parent $script:ProgramDir) $Name)) |
        Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($hit) { return $hit }
    return (Join-Path $script:ProgramDir $Name)
}
$script:AssetsDir = Find-Beside 'assets'

function Get-DataDir {
    <# Public tools: %APPDATA%\<App Name>. Never inside Source\ (keeps personal data out of git) or a
       release folder (each version has its own). CR_DATA_DIR overrides it (for tests). #>
    if ($env:CR_DATA_DIR) { return $env:CR_DATA_DIR }
    if (-not $script:IsPrivate) { return (Join-Path $env:APPDATA $script:AppName) }
    $up = Split-Path -Parent $script:ProgramDir
    if (@('Source', 'Builds') -contains (Split-Path -Leaf $up)) { return (Join-Path (Split-Path -Parent $up) 'Data') }
    return (Join-Path $script:ProgramDir 'Data')
}
$script:DataDir      = Get-DataDir
$script:SettingsPath = Join-Path $script:DataDir 'settings.json'
$script:LogPath      = Join-Path $script:DataDir "$($script:AppName).log"
if (-not (Test-Path -LiteralPath $script:DataDir)) { New-Item -ItemType Directory -Path $script:DataDir -Force | Out-Null }

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml, System.Windows.Forms

# ---------------------------------------------------------------------------
#  Small helpers
# ---------------------------------------------------------------------------
function Write-AppLog {
    param([string]$Message)
    try { Add-Content -LiteralPath $script:LogPath -Value ('{0}  {1}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $Message) -Encoding UTF8 }
    catch { Write-Verbose "Couldn't write the log: $($_.Exception.Message)" }
}

function Get-AssetImage {
    <# A frozen image for a WPF Image or window Icon, or $null if the asset is missing. #>
    param([string]$Name)
    $path = Join-Path $script:AssetsDir $Name
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    if ($Name -like '*.ico') { return [Windows.Media.Imaging.BitmapFrame]::Create((New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($path))), 'None', 'OnLoad') }   # every size of the .ico, so the taskbar and title bar get a sharp, full-size icon
    $img = New-Object Windows.Media.Imaging.BitmapImage
    $img.BeginInit()
    $img.StreamSource = New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($path))
    $img.CacheOption = 'OnLoad'
    $img.EndInit(); $img.Freeze()
    return $img
}


function Get-AppSetting {
    <# Settings from settings.json in the data folder, with the defaults for anything unset. #>
    $s = [ordered]@{
        Look        = 'System'    # Light, Dark or System (the same as Windows)
        SignInCheck = 'False'     # True: a shortcut in the Startup folder runs the sign-in check
        Window      = ''          # where the window was last: left,top,width,height,maximised
    }
    if (Test-Path -LiteralPath $script:SettingsPath) {
        try {
            $j = Get-Content -LiteralPath $script:SettingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($p in $j.PSObject.Properties) { if ($s.Contains($p.Name)) { $s[$p.Name] = [string]$p.Value } }
        } catch { Write-AppLog "settings.json couldn't be read: $($_.Exception.Message)" }
    }
    return $s
}

function Save-AppSetting {
    try { ConvertTo-Json -InputObject ([pscustomobject]$script:Settings) -Depth 3 | Set-Content -LiteralPath $script:SettingsPath -Encoding UTF8 }
    catch { Write-AppLog "settings.json couldn't be saved: $($_.Exception.Message)" }
}

# ---------------------------------------------------------------------------
#  Look: Light, Dark or System (follow Windows, the default), used from the next start.
#  The colour is $script:AccentColour at the top; there is no colour setting.
# ---------------------------------------------------------------------------
$script:Settings = Get-AppSetting
function Test-DarkLook {
    switch ($script:Settings.Look) {
        'Dark' { return $true }
        'Light' { return $false }
        default {
            try { return ([int](Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name AppsUseLightTheme -ErrorAction Stop).AppsUseLightTheme -eq 0) }
            catch { return $false }   # no Windows look setting to read: use the light look
        }
    }
}
$script:Dark = Test-DarkLook
function Get-Mix([string]$A, [string]$B, [double]$Part) {
    <# Colour A mixed with colour B: Part 0 is all B, 1 is all A. #>
    $ca = [Windows.Media.ColorConverter]::ConvertFromString($A); $cb = [Windows.Media.ColorConverter]::ConvertFromString($B)
    $m = { param($x, $y) [byte][Math]::Round($x * $Part + $y * (1 - $Part)) }
    return '#{0:X2}{1:X2}{2:X2}' -f (& $m $ca.R $cb.R), (& $m $ca.G $cb.G), (& $m $ca.B $cb.B)
}
$tint = if ($script:Dark) {
    @{ Accent = (Get-Mix $script:AccentColour '#FFFFFF' 0.55); Select = (Get-Mix $script:AccentColour '#121418' 0.45); Hover = (Get-Mix $script:AccentColour '#121418' 0.22); Band = (Get-Mix $script:AccentColour '#121418' 0.16) }
} else {
    @{ Accent = $script:AccentColour; Select = (Get-Mix $script:AccentColour '#FFFFFF' 0.16); Hover = (Get-Mix $script:AccentColour '#FFFFFF' 0.07); Band = (Get-Mix $script:AccentColour '#FFFFFF' 0.12) }
}
$script:Palette = if ($script:Dark) {
    @{ Page = '#121418'; Card = '#1A1D23'; Line = '#2C313A'; ScrollThumb = '#2C313A'; Ink = '#E6E9EF'; Soft = '#9AA2B1'; AccentInk = '#FFFFFF'
       Field = '#101216'; Good = '#4CC38A'; Warn = '#E8A93E'; Bad = '#F07178'; Gold = '#F2B33D' }
} else {
    @{ Page = '#F4F5F8'; Card = '#FFFFFF'; Line = '#D9DCE4'; ScrollThumb = '#858B97'; Ink = '#1B1F27'; Soft = '#5A6170'; AccentInk = '#FFFFFF'
       Field = '#FFFFFF'; Good = '#1E8A57'; Warn = '#9A5B00'; Bad = '#B3261E'; Gold = '#B7791F' }
}
foreach ($k in $tint.Keys) { $script:Palette[$k] = $tint[$k] }
$script:Palette['Fill'] = $script:AccentColour   # buttons and ticks: the full colour in both looks, so white text on it stays readable
$script:BrushConv = New-Object Windows.Media.BrushConverter
function Get-Brush([string]$Key) { return $script:BrushConv.ConvertFromString($script:Palette[$Key]) }

function Set-TitleBar([Windows.Window]$Window) {
    <# A dark title bar in the dark look (Windows 10 20H1 and later; older Windows ignores it). #>
    if (-not $script:Dark) { return }
    try {
        if (-not ('PcDwm' -as [type])) { Add-Type -Namespace '' -Name 'PcDwm' -MemberDefinition '[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(System.IntPtr h, int a, ref int v, int s);' }
        $h = (New-Object Windows.Interop.WindowInteropHelper $Window).EnsureHandle()
        $on = 1; [void][PcDwm]::DwmSetWindowAttribute($h, 20, [ref]$on, 4)
    } catch { Write-Verbose 'no dark title bar' }
}

function Expand-Xaml([string]$Xaml) {
    <# Puts the look's colours into a window's XAML ({Page}, {Ink} ...) and the shared styles in place of STYLES. #>
    $Xaml = $Xaml.Replace('STYLES', $script:Styles)
    foreach ($k in $script:Palette.Keys) { $Xaml = $Xaml.Replace("{$k}", $script:Palette[$k]) }
    return $Xaml
}

function New-XamlWindow {
    param([Parameter(Mandatory)][string]$Xaml, [Windows.Window]$Owner)
    $w = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml](Expand-Xaml $Xaml))))
    if ($Owner) { $w.Owner = $Owner; $w.Icon = $Owner.Icon; $w.Topmost = $Owner.Topmost }
    elseif ($script:AppIcon) { $w.Icon = $script:AppIcon }
    $w.Add_SourceInitialized({ Set-TitleBar $this })
    return $w
}
$script:AppIcon = Get-AssetImage 'Car-Reminders.ico'

# Shared styles: rounded buttons (normal and accent), slim scroll bars (as the Home Launcher's), text
# boxes, tick boxes, round choice buttons, drop-down lists, list rows and menus.
$script:Styles = @'
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Background" Value="{Card}"/><Setter Property="BorderBrush" Value="{Line}"/>
      <Setter Property="Padding" Value="14,6"/><Setter Property="Margin" Value="0,0,8,0"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6" Padding="{TemplateBinding Padding}" RenderTransformOrigin="0.5,0.5">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger>
          <Trigger Property="IsPressed" Value="True">
            <Setter TargetName="B" Property="Background" Value="{Select}"/><Setter TargetName="B" Property="BorderBrush" Value="{Accent}"/>
            <Setter TargetName="B" Property="RenderTransform"><Setter.Value><ScaleTransform ScaleX="0.96" ScaleY="0.96"/></Setter.Value></Setter>
          </Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Accent" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Background" Value="{Fill}"/><Setter Property="Foreground" Value="{AccentInk}"/><Setter Property="BorderBrush" Value="{Fill}"/><Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="B" Background="{TemplateBinding Background}" BorderThickness="0" CornerRadius="6" Padding="{TemplateBinding Padding}" RenderTransformOrigin="0.5,0.5">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.88"/></Trigger>
          <Trigger Property="IsPressed" Value="True">
            <Setter TargetName="B" Property="Opacity" Value="0.7"/>
            <Setter TargetName="B" Property="RenderTransform"><Setter.Value><ScaleTransform ScaleX="0.96" ScaleY="0.96"/></Setter.Value></Setter>
          </Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.45"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Small" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Padding" Value="9,4"/><Setter Property="Margin" Value="0,0,6,0"/><Setter Property="FontSize" Value="13"/>
    </Style>
    <Style x:Key="BuThumb" TargetType="Thumb">
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Thumb">
        <Border x:Name="T" CornerRadius="4" Background="{ScrollThumb}"/>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="T" Property="Background" Value="{Soft}"/></Trigger>
          <Trigger Property="IsDragging" Value="True"><Setter TargetName="T" Property="Background" Value="{Accent}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="BuPage" TargetType="RepeatButton">
      <Setter Property="Focusable" Value="False"/><Setter Property="IsTabStop" Value="False"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Background" Value="Transparent"/>
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Vertical">
          <Setter Property="Width" Value="12"/><Setter Property="MinWidth" Value="12"/>
          <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
            <Grid Background="Transparent">
              <Track x:Name="PART_Track" IsDirectionReversed="True" Width="6" HorizontalAlignment="Center" Margin="0,3">
                <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource BuPage}" Command="ScrollBar.PageUpCommand"/></Track.DecreaseRepeatButton>
                <Track.Thumb><Thumb Style="{StaticResource BuThumb}"/></Track.Thumb>
                <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource BuPage}" Command="ScrollBar.PageDownCommand"/></Track.IncreaseRepeatButton>
              </Track>
            </Grid>
            <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="PART_Track" Property="Width" Value="9"/></Trigger></ControlTemplate.Triggers>
          </ControlTemplate></Setter.Value></Setter>
        </Trigger>
        <Trigger Property="Orientation" Value="Horizontal">
          <Setter Property="Height" Value="12"/><Setter Property="MinHeight" Value="12"/>
          <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
            <Grid Background="Transparent">
              <Track x:Name="PART_Track" Height="6" VerticalAlignment="Center" Margin="3,0">
                <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource BuPage}" Command="ScrollBar.PageLeftCommand"/></Track.DecreaseRepeatButton>
                <Track.Thumb><Thumb Style="{StaticResource BuThumb}"/></Track.Thumb>
                <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource BuPage}" Command="ScrollBar.PageRightCommand"/></Track.IncreaseRepeatButton>
              </Track>
            </Grid>
            <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="PART_Track" Property="Height" Value="9"/></Trigger></ControlTemplate.Triggers>
          </ControlTemplate></Setter.Value></Setter>
        </Trigger>
      </Style.Triggers>
    </Style>
    <Style TargetType="TextBox">
      <Setter Property="Background" Value="{Field}"/><Setter Property="Foreground" Value="{Ink}"/><Setter Property="BorderBrush" Value="{Line}"/>
      <Setter Property="CaretBrush" Value="{Ink}"/><Setter Property="Padding" Value="8,0"/><Setter Property="VerticalContentAlignment" Value="Center"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox">
        <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6">
          <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{Accent}"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Margin" Value="0,8,0,0"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
        <StackPanel Orientation="Horizontal" Background="Transparent">
          <Border x:Name="Box" Width="18" Height="18" CornerRadius="4" Background="{Field}" BorderBrush="{Line}" BorderThickness="1" VerticalAlignment="Center">
            <TextBlock x:Name="Tick" Text="&#xE73E;" FontFamily="Segoe MDL2 Assets" FontSize="11" Foreground="{AccentInk}" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Collapsed"/>
          </Border>
          <ContentPresenter Margin="10,0,0,0" VerticalAlignment="Center"/>
        </StackPanel>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Box" Property="BorderBrush" Value="{Accent}"/></Trigger>
          <Trigger Property="IsChecked" Value="True">
            <Setter TargetName="Box" Property="Background" Value="{Fill}"/><Setter TargetName="Box" Property="BorderBrush" Value="{Fill}"/>
            <Setter TargetName="Tick" Property="Visibility" Value="Visible"/>
          </Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="ComboToggle" TargetType="ToggleButton">
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ToggleButton">
        <Border x:Name="B" Background="{Field}" BorderBrush="{Line}" BorderThickness="1" CornerRadius="6">
          <TextBlock Text="&#xE70D;" FontFamily="Segoe MDL2 Assets" FontSize="10" Foreground="{Soft}" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,12,0"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{Accent}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ComboBox">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Height" Value="32"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ComboBox">
        <Grid>
          <ToggleButton Style="{StaticResource ComboToggle}" Focusable="False" ClickMode="Press"
                        IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}"/>
          <ContentPresenter Content="{TemplateBinding SelectionBoxItem}" Margin="10,0,32,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
          <Popup IsOpen="{TemplateBinding IsDropDownOpen}" Placement="Bottom" AllowsTransparency="True" Focusable="False" PopupAnimation="Fade">
            <Border Background="{Card}" BorderBrush="{Line}" BorderThickness="1" CornerRadius="6" Padding="4" Margin="0,4,0,0"
                    MinWidth="{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}">
              <ScrollViewer MaxHeight="420" VerticalScrollBarVisibility="Auto"><ItemsPresenter/></ScrollViewer>
            </Border>
          </Popup>
        </Grid>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ComboBoxItem">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ComboBoxItem">
        <Border x:Name="B" Background="Transparent" Padding="10,7" CornerRadius="4"><ContentPresenter/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger>
          <Trigger Property="IsSelected" Value="True"><Setter TargetName="B" Property="Background" Value="{Select}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ListBoxItem">
      <Setter Property="Padding" Value="0"/><Setter Property="HorizontalContentAlignment" Value="Stretch"/><Setter Property="Foreground" Value="{Ink}"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
        <Border x:Name="B" Background="Transparent" Padding="10,6" CornerRadius="6" Margin="0,0,0,2"><ContentPresenter/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger>
          <Trigger Property="IsSelected" Value="True"><Setter TargetName="B" Property="Background" Value="{Select}"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ContextMenu">
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ContextMenu">
        <Border Background="{Card}" BorderBrush="{Line}" BorderThickness="1" CornerRadius="6" Padding="4"><StackPanel IsItemsHost="True"/></Border>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="MenuItem">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="MenuItem">
        <Border x:Name="B" Background="Transparent" Padding="12,7" CornerRadius="4"><ContentPresenter ContentSource="Header"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="{Card}"/><Setter Property="BorderBrush" Value="{Line}"/><Setter Property="BorderThickness" Value="1"/><Setter Property="CornerRadius" Value="8"/>
    </Style>
    <Style TargetType="RadioButton">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Margin" Value="0,8,0,0"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
        <StackPanel Orientation="Horizontal" Background="Transparent">
          <Border x:Name="Ring" Width="18" Height="18" CornerRadius="9" Background="{Field}" BorderBrush="{Line}" BorderThickness="1" VerticalAlignment="Center">
            <Ellipse x:Name="Dot" Width="8" Height="8" Fill="{AccentInk}" Visibility="Collapsed"/>
          </Border>
          <ContentPresenter Margin="10,0,0,0" VerticalAlignment="Center"/>
        </StackPanel>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Ring" Property="BorderBrush" Value="{Accent}"/></Trigger>
          <Trigger Property="IsChecked" Value="True">
            <Setter TargetName="Ring" Property="Background" Value="{Fill}"/><Setter TargetName="Ring" Property="BorderBrush" Value="{Fill}"/>
            <Setter TargetName="Dot" Property="Visibility" Value="Visible"/>
          </Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Section" TargetType="TextBlock">
      <Setter Property="FontSize" Value="13"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Foreground" Value="{Accent}"/><Setter Property="Margin" Value="0,18,0,6"/>
    </Style>
'@

#region MESSAGES
# ---------------------------------------------------------------------------
#  Messages and questions in the app's own look (not Windows' grey MessageBox)
# ---------------------------------------------------------------------------
$script:MessageXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        SizeToContent="Height" Width="500" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="14" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <StackPanel Margin="22,18,22,16">
    <TextBlock x:Name="MsgText" TextWrapping="Wrap" LineHeight="21"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,18,0,0">
      <Button x:Name="MsgYes" Style="{StaticResource Accent}" MinWidth="84" IsDefault="True"/>
      <Button x:Name="MsgNo" MinWidth="84" Margin="0" IsCancel="True"/>
    </StackPanel>
  </StackPanel>
</Window>
'@

function Show-AppMessage {
    <# A message, or a question (with -NoText: $true for the first button). #>
    param([Parameter(Mandatory)][string]$Text, [string]$Title = $script:AppName, [string]$YesText = 'OK', [string]$NoText,
          [Windows.Window]$Owner = $script:Window)
    $w = New-XamlWindow $script:MessageXaml $Owner
    if (-not $Owner) { $w.WindowStartupLocation = 'CenterScreen' }
    $w.Title = $Title
    $w.FindName('MsgText').Text = $Text
    $yes = $w.FindName('MsgYes'); $no = $w.FindName('MsgNo')
    $yes.Content = $YesText
    if ($NoText) { $no.Content = $NoText } else { $no.Visibility = 'Collapsed'; $yes.Margin = '0'; $yes.IsCancel = $true }
    $script:MsgAnswer = $false
    $yes.Add_Click({ $script:MsgAnswer = $true; [Windows.Window]::GetWindow($this).Close() })
    $no.Add_Click({ [Windows.Window]::GetWindow($this).Close() })
    [void]$w.ShowDialog()
    return $script:MsgAnswer
}
#endregion MESSAGES

$script:GB    = [Globalization.CultureInfo]::GetCultureInfo('en-GB')
$script:Pound = [string][char]0x00A3
$script:Dot   = ' ' + [char]0x00B7 + ' '

#region ABOUT-BOX
# ---------------------------------------------------------------------------
#  About box (house style): logo, name, version, the one-line description,
#  the copyright and MIT licence, the repo link and where your data lives.
# ---------------------------------------------------------------------------
$script:AboutXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        SizeToContent="WidthAndHeight" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="13" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <StackPanel Margin="22" MaxWidth="480">
    <StackPanel Orientation="Horizontal">
      <Image x:Name="AboutLogo" Width="64" Height="64" Margin="0,0,16,0" RenderOptions.BitmapScalingMode="HighQuality"/>
      <StackPanel VerticalAlignment="Center">
        <TextBlock x:Name="AboutName" FontSize="20" FontWeight="SemiBold" TextWrapping="Wrap"/>
        <TextBlock x:Name="AboutVersion" Foreground="{Soft}"/>
      </StackPanel>
    </StackPanel>
    <TextBlock x:Name="AboutDescription" TextWrapping="Wrap" Margin="0,14,0,0"/>
    <TextBlock x:Name="AboutNote" TextWrapping="Wrap" Margin="0,10,0,0" Foreground="{Soft}"/>
    <TextBlock x:Name="AboutData" TextWrapping="Wrap" Margin="0,10,0,0" Foreground="{Soft}"/>
    <TextBlock Margin="0,10,0,0"><Hyperlink x:Name="AboutRepo" Foreground="{Accent}"><Run x:Name="AboutRepoText"/></Hyperlink></TextBlock>
    <TextBlock x:Name="AboutCopyright" Margin="0,4,0,0" Foreground="{Soft}"/>
    <Button x:Name="AboutClose" Content="Close" HorizontalAlignment="Right" MinWidth="80" Margin="0,16,0,0" IsDefault="True" IsCancel="True"/>
  </StackPanel>
</Window>
'@

function Show-About {
    param([Windows.Window]$Owner)
    $w = New-XamlWindow $script:AboutXaml $Owner
    $w.Title = "About $script:AppName"
    $w.FindName('AboutLogo').Source       = Get-AssetImage 'Car-Reminders.png'
    $w.FindName('AboutName').Text         = $script:AppName
    $w.FindName('AboutVersion').Text      = "Version $script:AppVersion"
    $w.FindName('AboutDescription').Text  = $script:Description
    $w.FindName('AboutNote').Text         = 'Car Reminders only reminds you: it doesn''t tax, insure or book anything, and it sends nothing anywhere. The GOV.UK links open the official pages in your browser.'
    $w.FindName('AboutData').Text         = "Your cars, dates and settings are kept on this PC in $script:DataDir"
    $w.FindName('AboutRepoText').Text     = $script:RepoUrl
    $w.FindName('AboutRepo').NavigateUri  = [Uri]$script:RepoUrl
    $w.FindName('AboutRepo').Add_RequestNavigate({ param($s, $e) Start-Process $e.Uri.AbsoluteUri; $e.Handled = $true })
    $w.FindName('AboutCopyright').Text    = "$script:Copyright" + $script:Dot + 'MIT licence'
    $w.FindName('AboutClose').Add_Click({ [Windows.Window]::GetWindow($this).Close() })
    [void]$w.ShowDialog()
}
#endregion ABOUT-BOX

# ---------------------------------------------------------------------------
#  Help
# ---------------------------------------------------------------------------
$script:HelpText = @'
=== Getting started
## What it does
Car Reminders keeps the dates that matter for each of your cars in one place: the MOT, road tax, insurance, service, breakdown cover and anything else you want reminding about. The Coming up list shows what's overdue in red and what's due soon in amber, with how many days are left, so nothing slips by.
## Adding a car
1. Click Add car. Give it a name you know it by (such as Blue Focus or The van), and the make and model and registration if you like.
2. Type any dates you already know (MOT due, road tax due, insurance renews, service due) and each one becomes a reminder. Leave a date empty to skip it.
3. Click Add car at the bottom of that window to keep it.
The cars are listed on the left: click one to see only its dates, or All cars to see everything. Each car shows how many of its dates are overdue or due soon.
- To add or change a car's dates later, pick the car and click Edit car (or double-click it): the same date boxes are there, showing the dates it has now.
- To take a car off the list, pick it and click Remove car (under the cars). Its dates and history go too, so do a Backup first if you might want them back.
## Adding a reminder
Click Add reminder (it's for the car you've picked on the left). Pick what it is: MOT, Road tax, Insurance, Service, Breakdown cover or Other. The name, how often it comes round and how early to warn you are filled in for you, and you can change any of them. The company, cost and notes are there if you want them.
## Typing dates
Type a date the way you'd write it, such as 12/3/2027, 12 Mar 2027 or 12 March 2027. The day it means is shown underneath, so you can see it's right. Today puts in today's date, and Clear empties the box.

=== Your dates
## Coming up, All and Done
- Coming up shows only what's overdue or due within its warning time (30 days for most things; you can change it on each reminder).
- All shows every date, soonest first.
- Done shows the history: everything you've marked as done, newest first, with the date, cost and mileage.
- Find (with its Clear button) looks through the names, cars, companies and notes.
Overdue is red, due soon is amber and the rest are green.
## When something's done
Pick it and click Done (or double-click it and click Done there). Put in the day it was done, and the cost, company and mileage if you like. Next due is worked out for you: a year on for most things, from the date it was due. You can change it, or empty it if it won't come round again. The old date goes into the car's history on the Done tab.
## The MOT and service
The MOT works the way the rules do: an MOT done up to a month (less a day) before it runs out keeps its date, so the next one is due a year after the old date. Done any earlier, or late, the next one is due a year (less a day) after the test. A service is counted from the day it was done.
## GOV.UK links
For an MOT, Check MOT on GOV.UK opens the official Check the MOT status of a vehicle page; for road tax, Tax it on GOV.UK opens Tax your vehicle. If the car has a registration, it's copied first, so you can paste it straight in. Car Reminders doesn't look anything up itself and sends nothing anywhere.

=== Reminders
## On your calendar
Save to calendar saves every date as a calendar file (.ics), each with a reminder at its warning time. Open it with Outlook or Windows Calendar, or send it to your phone, to have the dates there too. It's a copy: save it again after you change the dates.
## At sign-in
In Settings, tick Check when I sign in to Windows. Each time you sign in, Car Reminders looks at your dates, and if anything is overdue or due soon it shows a small window with them; if not, it shows nothing.
- Open Car Reminders in that window opens the app itself; Close just shuts the window.
- This puts a shortcut called Car Reminders check in your Startup folder (untick it to take it away).
- The shortcut is pointed at the copy of Car Reminders you start, so start the new one once after an update.

=== More
## Backup and restore
Settings has Backup, which saves your cars, dates, history and settings as one zip, and Restore, which puts a backup back. Restore keeps your current list as a copy first, so nothing is lost.
## Settings
Settings has the look: Light, Dark or the same as Windows (the start setting), used from the next start, the sign-in check and Backup and Restore. Settings stays open after Save; Close shuts it.
## Keys
- F1 opens Help.
- In the list: Enter edits the one you're on, D marks it done, Delete removes it.
- Ctrl+F goes to Find; Escape empties it.
## Where your data is kept
Your cars, dates, history and settings are kept on this PC in %APPDATA%\Car Reminders (cars.json and settings.json). About shows the full path. Registrations and everything else stay on this PC: nothing is sent anywhere.
'@

function Show-Help {
    <# Help, one page per topic (buttons along the top). -Topic opens a page, such as More. #>
    param([string]$Topic = 'Getting started', $Owner = $script:Window)
    $x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="1100" Height="880" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="14.5" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <DockPanel Margin="24,18,24,16">
    <WrapPanel x:Name="HelpTabs" DockPanel.Dock="Top" Margin="0,0,0,14"/>
    <Button x:Name="HelpClose" DockPanel.Dock="Bottom" Content="Close" HorizontalAlignment="Right" MinWidth="80" Margin="0,14,0,0" IsCancel="True" IsDefault="True"/>
    <Border BorderBrush="{Line}" BorderThickness="0,1,0,0" Padding="0,10,0,0">
      <ScrollViewer x:Name="HelpScroll" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="HelpHost" Margin="0,0,14,0" MaxWidth="880" HorizontalAlignment="Left"/></ScrollViewer>
    </Border>
  </DockPanel>
</Window>
'@
    $w = New-XamlWindow $x $Owner
    $w.Title = "$script:AppName Help"
    $pages = [ordered]@{}
    $name = ''
    foreach ($line in ($script:HelpText -split "`r?`n")) {
        if ($line -match '^=== (.+)$') { $name = $Matches[1]; $pages[$name] = New-Object System.Collections.Generic.List[string]; continue }
        if ($name) { $pages[$name].Add($line) }
    }
    $state = @{ Window = $w; Pages = $pages; Host = $w.FindName('HelpHost'); Scroll = $w.FindName('HelpScroll'); Tabs = $w.FindName('HelpTabs'); Buttons = @{} }
    $state.Show = {
        param($st, [string]$Page)
        $hostPanel = $st.Host
        $hostPanel.Children.Clear()
        foreach ($k in $st.Buttons.Keys) {
            $b = $st.Buttons[$k]
            if ($k -eq $Page) { $b.Style = $st.Window.FindResource('Accent') } else { $b.ClearValue([Windows.FrameworkElement]::StyleProperty) }
        }
        $title = New-Object Windows.Controls.TextBlock
        $title.Text = $Page; $title.FontSize = 22; $title.FontWeight = 'SemiBold'; $title.Margin = '0,0,0,4'
        [void]$hostPanel.Children.Add($title)
        foreach ($line in $st.Pages[$Page]) {
            if (-not $line.Trim()) { continue }
            $tb = New-Object Windows.Controls.TextBlock
            $tb.TextWrapping = 'Wrap'; $tb.LineHeight = 22
            if ($line -match '^## (.+)$') {
                $tb.Text = $Matches[1]; $tb.FontWeight = 'SemiBold'; $tb.FontSize = 16; $tb.Foreground = Get-Brush 'Accent'; $tb.Margin = '0,16,0,6'
                [void]$hostPanel.Children.Add($tb); continue
            }
            $mark = ''
            if ($line -match '^(\d+)\. (.+)$') { $mark = "$($Matches[1])."; $line = $Matches[2] }
            elseif ($line -match '^- (.+)$') { $mark = [string][char]0x2022; $line = $Matches[1] }
            if ($mark) {
                $row = New-Object Windows.Controls.DockPanel
                $row.Margin = '6,2,0,4'
                $m = New-Object Windows.Controls.TextBlock
                $m.Text = $mark; $m.Width = 26; $m.Foreground = Get-Brush 'Accent'; $m.FontWeight = 'SemiBold'; $m.LineHeight = 22
                [Windows.Controls.DockPanel]::SetDock($m, 'Left')
                $tb.Text = $line
                [void]$row.Children.Add($m); [void]$row.Children.Add($tb)
                [void]$hostPanel.Children.Add($row); continue
            }
            $tb.Text = $line; $tb.Margin = '0,0,0,6'
            [void]$hostPanel.Children.Add($tb)
        }
        $st.Scroll.ScrollToTop()
    }
    foreach ($p in $pages.Keys) {
        $b = New-Object Windows.Controls.Button
        $b.Content = $p; $b.Margin = '0,0,8,8'; $b.MinWidth = 90; $b.Tag = @{ St = $state; Page = $p }
        $b.Add_Click({ & $this.Tag.St.Show $this.Tag.St $this.Tag.Page })
        $state.Buttons[$p] = $b
        [void]$state.Tabs.Children.Add($b)
    }
    if (-not $pages.Contains($Topic)) { $Topic = @($pages.Keys)[0] }
    & $state.Show $state $Topic
    $w.FindName('HelpClose').Add_Click({ [Windows.Window]::GetWindow($this).Close() })
    [void]$w.ShowDialog()
}

#region DATA
# ---------------------------------------------------------------------------
#  Your cars, their reminders and the history: cars.json in the data folder.
# ---------------------------------------------------------------------------
$script:DataPath = Join-Path $script:DataDir 'cars.json'

# What each kind of reminder starts with: how often it comes round (months, 0 = once), how many
# days before to warn, and the GOV.UK page it links to.
$script:Kinds = [ordered]@{
    'MOT'             = @{ Repeat = 12; Warn = 30; Link = 'https://www.gov.uk/check-mot-status'; LinkText = 'Check MOT on GOV.UK' }
    'Road tax'        = @{ Repeat = 12; Warn = 30; Link = 'https://www.gov.uk/vehicle-tax'; LinkText = 'Tax it on GOV.UK' }
    'Insurance'       = @{ Repeat = 12; Warn = 30; Link = ''; LinkText = '' }
    'Service'         = @{ Repeat = 12; Warn = 30; Link = ''; LinkText = '' }
    'Breakdown cover' = @{ Repeat = 12; Warn = 30; Link = ''; LinkText = '' }
    'Other'           = @{ Repeat = 0;  Warn = 14; Link = ''; LinkText = '' }
}
$script:Repeats = [ordered]@{ 0 = 'Once (doesn''t repeat)'; 1 = 'Every month'; 3 = 'Every 3 months'; 6 = 'Every 6 months'; 12 = 'Every year'; 24 = 'Every 2 years'; 36 = 'Every 3 years'; 120 = 'Every 10 years' }

function Get-Today {
    <# Today, or CR_TODAY (yyyy-MM-dd) for tests and screenshots. #>
    if ($env:CR_TODAY -match '^\d{4}-\d{2}-\d{2}$') { return [datetime]::ParseExact($env:CR_TODAY, 'yyyy-MM-dd', $script:GB) }
    return [datetime]::Today
}

function ConvertTo-Day([string]$Text) {
    <# A typed date (12/3/2027, 12 Mar 2027, 2027-03-12 ...) as a [datetime], or $null. #>
    $t = ($Text -replace '\s+', ' ').Trim().Trim('.')
    if (-not $t) { return $null }
    $t = $t -replace '(?<=\d)(st|nd|rd|th)\b', ''
    $withYear = [string[]]@('d/M/yyyy', 'd/M/yy', 'd-M-yyyy', 'd-M-yy', 'd.M.yyyy', 'd.M.yy', 'yyyy-M-d', 'd MMM yyyy', 'd MMMM yyyy', 'd MMM yy', 'd MMMM yy',
                            'ddd d MMM yyyy', 'dddd d MMMM yyyy', 'MMM d yyyy', 'MMMM d yyyy', 'd-MMM-yyyy', 'd-MMM-yy')
    $noYear   = [string[]]@('d/M', 'd-M', 'd MMM', 'd MMMM')
    $styles = [Globalization.DateTimeStyles]::AllowWhiteSpaces
    $d = [datetime]::MinValue
    if ([datetime]::TryParseExact($t, $withYear, $script:GB, $styles, [ref]$d)) { return $d.Date }
    if ([datetime]::TryParseExact($t, $noYear, $script:GB, $styles, [ref]$d)) {
        # No year typed: the next time that day comes round (today counts).
        $today = Get-Today
        try { $d = New-Object DateTime $today.Year, $d.Month, $d.Day } catch { return $null }   # 29 Feb in a year without one
        if ($d -lt $today) { $d = $d.AddYears(1) }
        return $d
    }
    if ([datetime]::TryParse($t, $script:GB, [Globalization.DateTimeStyles]::AllowWhiteSpaces, [ref]$d)) { return $d.Date }
    return $null
}

function ConvertFrom-IsoDay([string]$Iso) {
    if (-not $Iso) { return $null }
    try { return [datetime]::ParseExact($Iso, 'yyyy-MM-dd', $script:GB) } catch { return $null }   # not a date: treated as none
}
function Format-Day($Day, [switch]$Long) {
    if ($null -eq $Day) { return '' }
    if ($Long) { return $Day.ToString('dddd d MMMM yyyy', $script:GB) }
    return $Day.ToString('ddd d MMM yyyy', $script:GB)
}
function Format-Iso($Day) { if ($null -eq $Day) { return '' } return $Day.ToString('yyyy-MM-dd', $script:GB) }

function Format-When([int]$Days) {
    <# How far away a date is, in plain words. #>
    switch ($Days) {
        0 { return 'today' }
        1 { return 'tomorrow' }
        -1 { return 'yesterday' }
    }
    if ($Days -lt 0) {
        $n = -$Days
        if ($n -le 60) { return "$n days ago" }
        return ('about {0} months ago' -f [Math]::Round($n / 30.44))
    }
    if ($Days -le 60) { return "in $Days days" }
    $m = [Math]::Round($Days / 30.44)
    if ($m -ge 24) { return ('in about {0} years' -f [Math]::Round($Days / 365.25)) }
    return "in about $m months"
}

function ConvertTo-Money([string]$Text) {
    <# '£123.45', '123', '1,200' as a [decimal], or $null. '' is $null. #>
    $t = ($Text -replace '[\s,]', '').Replace($script:Pound, '')
    if (-not $t) { return $null }
    $v = [decimal]0
    if ([decimal]::TryParse($t, [Globalization.NumberStyles]::Number, $script:GB, [ref]$v) -and $v -ge 0) { return $v }
    return $null
}
function Format-Money($Value) {
    if ($null -eq $Value -or "$Value" -eq '') { return '' }
    $v = ConvertTo-Money "$Value"
    if ($null -eq $v) { return '' }
    if ($v -eq [Math]::Floor($v)) { return $script:Pound + $v.ToString('#,0', $script:GB) }
    return $script:Pound + $v.ToString('#,0.00', $script:GB)
}

function New-Id { return [guid]::NewGuid().ToString('N').Substring(0, 12) }

function Import-CarData {
    <# Reads cars.json. A file that can't be read is kept aside (renamed), never overwritten. #>
    $script:Data = [pscustomobject]@{ format = 1; cars = @(); reminders = @(); history = @() }
    if (-not (Test-Path -LiteralPath $script:DataPath)) { return $null }
    try {
        $j = Get-Content -LiteralPath $script:DataPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $script:Data.cars      = @($j.cars | Where-Object { $_ })
        $script:Data.reminders = @($j.reminders | Where-Object { $_ })
        $script:Data.history   = @($j.history | Where-Object { $_ })
        return $null
    } catch {
        $aside = Join-Path $script:DataDir ('cars (could not be read {0}).json' -f (Get-Date).ToString('yyyy-MM-dd HHmmss'))
        Write-AppLog "cars.json couldn't be read: $($_.Exception.Message). Kept as $aside"
        try { Copy-Item -LiteralPath $script:DataPath -Destination $aside } catch { Write-AppLog "Couldn't keep a copy: $($_.Exception.Message)" }
        return "Your list couldn't be read, so it was kept as `"$(Split-Path -Leaf $aside)`" in $script:DataDir and you're starting with an empty list."
    }
}

function Save-CarData {
    <# Writes cars.json safely: to a new file first, then swapped in, keeping the last one as cars.json.bak. #>
    $json = ConvertTo-Json -InputObject $script:Data -Depth 6
    $tmp = "$script:DataPath.new"
    [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding $false))
    if (Test-Path -LiteralPath $script:DataPath) { Copy-Item -LiteralPath $script:DataPath -Destination "$script:DataPath.bak" -Force }
    Move-Item -LiteralPath $tmp -Destination $script:DataPath -Force
}

function Get-Car([string]$Id) { return ($script:Data.cars | Where-Object { $_.id -eq $Id } | Select-Object -First 1) }
function Get-CarLabel($Car) {
    if (-not $Car) { return 'No car' }
    return $Car.name
}

function Get-Status($Rem) {
    <# Overdue, Soon, OK or None (no date), with the days left. #>
    $due = ConvertFrom-IsoDay $Rem.due
    if ($null -eq $due) { return @{ State = 'None'; Days = [int]::MaxValue; Due = $null } }
    $days = [int]($due - (Get-Today)).TotalDays
    $warn = 30; [void][int]::TryParse("$($Rem.warnDays)", [ref]$warn)
    $state = if ($days -lt 0) { 'Overdue' } elseif ($days -le $warn) { 'Soon' } else { 'OK' }
    return @{ State = $state; Days = $days; Due = $due }
}

function Get-NextDue($Rem, [datetime]$DoneOn) {
    <# When it's next due after being done on DoneOn, or $null if it doesn't repeat.
       MOT: done up to a month (less a day) before it runs out, it keeps its date (a year on);
       otherwise it's a year (less a day) from the test. Service: counted from the day it was done.
       Anything else: from the date it was due, moved on until it's after the day it was done. #>
    $months = 0; [void][int]::TryParse("$($Rem.repeat)", [ref]$months)
    if ($months -le 0) { return $null }
    $due = ConvertFrom-IsoDay $Rem.due
    if ($Rem.kind -eq 'MOT' -and $months -eq 12) {
        if ($null -ne $due -and $DoneOn -le $due -and $DoneOn -ge $due.AddMonths(-1).AddDays(1)) { return $due.AddYears(1) }
        return $DoneOn.AddYears(1).AddDays(-1)
    }
    if ($Rem.kind -eq 'Service' -or $null -eq $due) { return $DoneOn.AddMonths($months) }
    $next = $due.AddMonths($months)
    $n = 0
    while ($next -le $DoneOn -and $n -lt 1000) { $n++; $next = $due.AddMonths($months * ($n + 1)) }
    return $next
}

function Get-RepeatText($Months) {
    $m = 0; [void][int]::TryParse("$Months", [ref]$m)
    if ($script:Repeats.Contains($m)) { return $script:Repeats[$m] }
    return "Every $m months"
}
#endregion DATA

#region FORMS
# ---------------------------------------------------------------------------
#  Forms (car, reminder, done): a shell window with rows added in code. Every
#  type-in box has a Clear button; date boxes also have Today and show the day.
# ---------------------------------------------------------------------------
$script:FormXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        SizeToContent="Height" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="14" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
    <Style x:Key="Label" TargetType="TextBlock"><Setter Property="Foreground" Value="{Soft}"/><Setter Property="FontSize" Value="12.5"/><Setter Property="Margin" Value="0,10,0,4"/></Style>
  </Window.Resources>
  <StackPanel Margin="22,6,22,16">
    <TextBlock x:Name="FormIntro" TextWrapping="Wrap" Margin="0,12,0,0" Visibility="Collapsed"/>
    <StackPanel x:Name="FormHost"/>
    <DockPanel Margin="0,20,0,0">
      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
        <Button x:Name="FormSave" Content="Save" Style="{StaticResource Accent}" MinWidth="90" IsDefault="True"/>
        <Button x:Name="FormCancel" Content="Cancel" MinWidth="90" Margin="0" IsCancel="True"/>
      </StackPanel>
      <TextBlock x:Name="FormMsg" VerticalAlignment="Center" TextWrapping="Wrap" Margin="0,0,12,0" Foreground="{Bad}"/>
    </DockPanel>
  </StackPanel>
</Window>
'@

function New-Form([string]$Title, [int]$Width = 560, [string]$SaveText = 'Save', [string]$Intro) {
    $w = New-XamlWindow $script:FormXaml $script:Window
    $w.Title = $Title; $w.Width = $Width
    $w.FindName('FormSave').Content = $SaveText
    if ($Intro) { $i = $w.FindName('FormIntro'); $i.Text = $Intro; $i.Visibility = 'Visible' }
    $w.FindName('FormCancel').Add_Click({ [Windows.Window]::GetWindow($this).Close() })
    return @{ Window = $w; Host = $w.FindName('FormHost'); Msg = $w.FindName('FormMsg'); Save = $w.FindName('FormSave'); Fields = @{}; First = $null }
}

function Add-FormHeading($Form, [string]$Text) {
    $tb = New-Object Windows.Controls.TextBlock
    $tb.Text = $Text; $tb.Style = $Form.Window.FindResource('Section')
    [void]$Form.Host.Children.Add($tb)
}

function Add-FormLabel($Form, [string]$Text, $Parent) {
    $tb = New-Object Windows.Controls.TextBlock
    $tb.Text = $Text; $tb.Style = $Form.Window.FindResource('Label')
    if ($Parent) { [void]$Parent.Children.Add($tb) } else { [void]$Form.Host.Children.Add($tb) }
}

function New-ClearButton($Form, [Windows.Controls.TextBox]$Box) {
    $b = New-Object Windows.Controls.Button
    $b.Content = 'Clear'; $b.Style = $Form.Window.FindResource('Small'); $b.Margin = '8,0,0,0'
    $b.ToolTip = 'Empty this box'; $b.Tag = $Box; $b.IsEnabled = [bool]$Box.Text
    [Windows.Controls.DockPanel]::SetDock($b, 'Right')
    $b.Add_Click({ $this.Tag.Clear(); [void]$this.Tag.Focus() })
    $Box.Add_TextChanged({ $this.Tag.Clear.IsEnabled = [bool]$this.Text })
    return $b
}

function Add-FormText($Form, [string]$Key, [string]$Label, [string]$Value, [string]$Tip, $Parent) {
    Add-FormLabel $Form $Label $Parent
    $dp = New-Object Windows.Controls.DockPanel
    $box = New-Object Windows.Controls.TextBox
    $box.Height = 32; $box.Text = $Value; $box.Name = 'F_' + ($Key -replace '\W', '')
    $Form.Window.RegisterName($box.Name, $box)   # so FindName finds it
    if ($Tip){ $box.ToolTip = $Tip }
    $box.Tag = @{ Clear = $null; Info = $null }
    $clear = New-ClearButton $Form $box
    $box.Tag.Clear = $clear
    [void]$dp.Children.Add($clear); [void]$dp.Children.Add($box)
    if ($Parent) { [void]$Parent.Children.Add($dp) } else { [void]$Form.Host.Children.Add($dp) }
    $Form.Fields[$Key] = $box
    if (-not $Form.First) { $Form.First = $box }
    return $box
}

function Update-DateInfo([Windows.Controls.TextBox]$Box) {
    $info = $Box.Tag.Info
    if (-not $info) { return }
    if (-not $Box.Text.Trim()) { $info.Text = $Box.Tag.Empty; $info.Foreground = Get-Brush 'Soft'; return }
    $d = ConvertTo-Day $Box.Text
    if ($null -eq $d) { $info.Text = 'Not a date I know. Try 12/3/2027 or 12 Mar 2027.'; $info.Foreground = Get-Brush 'Bad'; return }
    $info.Text = (Format-Day $d -Long) + $script:Dot + (Format-When ([int]($d - (Get-Today)).TotalDays))
    $info.Foreground = Get-Brush 'Soft'
}

function Add-FormDate($Form, [string]$Key, [string]$Label, $Value, [string]$Empty = 'Type a date, such as 12/3/2027.', $Parent) {
    Add-FormLabel $Form $Label $Parent
    $dp = New-Object Windows.Controls.DockPanel
    $box = New-Object Windows.Controls.TextBox
    $box.Height = 32; $box.Name = 'F_' + ($Key -replace '\W', '')
    $Form.Window.RegisterName($box.Name, $box)   # so FindName finds it
    $box.ToolTip = 'Type it the way you''d write it: 12/3/2027, 12 Mar 2027 or 12 March 2027'
    $info = New-Object Windows.Controls.TextBlock
    $info.FontSize = 12; $info.Margin = '2,4,0,0'; $info.TextWrapping = 'Wrap'
    $box.Tag = @{ Clear = $null; Info = $info; Empty = $Empty }
    $clear = New-ClearButton $Form $box
    $box.Tag.Clear = $clear
    $today = New-Object Windows.Controls.Button
    $today.Content = 'Today'; $today.Style = $Form.Window.FindResource('Small'); $today.Margin = '8,0,0,0'; $today.Tag = $box
    $today.ToolTip = 'Put in today''s date'
    [Windows.Controls.DockPanel]::SetDock($today, 'Right')
    $today.Add_Click({ $this.Tag.Text = (Get-Today).ToString('d/M/yyyy', $script:GB); [void]$this.Tag.Focus() })
    $box.Add_TextChanged({ Update-DateInfo $this })
    [void]$dp.Children.Add($clear); [void]$dp.Children.Add($today); [void]$dp.Children.Add($box)
    $panel = New-Object Windows.Controls.StackPanel
    [void]$panel.Children.Add($dp); [void]$panel.Children.Add($info)
    if ($Parent) { [void]$Parent.Children.Add($panel) } else { [void]$Form.Host.Children.Add($panel) }
    if ($null -ne $Value) { $box.Text = $Value.ToString('d/M/yyyy', $script:GB) }
    Update-DateInfo $box
    $Form.Fields[$Key] = $box
    if (-not $Form.First) { $Form.First = $box }
    return $box
}

function Add-FormCombo($Form, [string]$Key, [string]$Label, [object[]]$Items, $Selected, $Parent) {
    <# Items: @{ Text; Value } pairs. #>
    Add-FormLabel $Form $Label $Parent
    $cb = New-Object Windows.Controls.ComboBox
    foreach ($it in $Items) {
        $ci = New-Object Windows.Controls.ComboBoxItem
        $ci.Content = $it.Text; $ci.Tag = $it.Value
        [void]$cb.Items.Add($ci)
        if ("$($it.Value)" -eq "$Selected") { $cb.SelectedItem = $ci }
    }
    if ($cb.SelectedIndex -lt 0 -and $cb.Items.Count) { $cb.SelectedIndex = 0 }
    if ($Parent) { [void]$Parent.Children.Add($cb) } else { [void]$Form.Host.Children.Add($cb) }
    $Form.Fields[$Key] = $cb
    return $cb
}

function New-TwoColumns($Form) {
    <# Two columns side by side; returns the two StackPanels. #>
    $g = New-Object Windows.Controls.Grid
    foreach ($wd in '*', '16', '*') { $c = New-Object Windows.Controls.ColumnDefinition; $c.Width = $wd; $g.ColumnDefinitions.Add($c) }
    $a = New-Object Windows.Controls.StackPanel; $b = New-Object Windows.Controls.StackPanel
    [Windows.Controls.Grid]::SetColumn($b, 2)
    [void]$g.Children.Add($a); [void]$g.Children.Add($b)
    [void]$Form.Host.Children.Add($g)
    return @($a, $b)
}

function Get-ComboValue($Combo) { if ($Combo.SelectedItem) { return $Combo.SelectedItem.Tag } return $null }

function Show-Form($Form, [scriptblock]$OnSave) {
    <# Shows the form. OnSave returns an error to show (the form stays open) or nothing (it closes).
       Returns $true when it was saved. #>
    $script:FormSaved = $false
    $script:FormOnSave = $OnSave
    $Form.Save.Add_Click({
            $wnd = [Windows.Window]::GetWindow($this)
            $msg = $wnd.FindName('FormMsg')
            try {
                $err = & $script:FormOnSave
                if ($err) { $msg.Text = $err; return }
                $script:FormSaved = $true
                $wnd.Close()
            } catch {
                Write-AppLog "Error: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)"
                $msg.Text = "Something went wrong: $($_.Exception.Message)"
            }
        })
    $first = $Form.First
    if ($script:FormShot) { $Form.Window.Add_ContentRendered({ & $script:FormShot $this }) }   # tests and screenshots only (tools\Test-CarReminders.ps1)
    $Form.Window.Add_ContentRendered({ if ($first) { [void]$first.Focus(); $first.SelectAll() } }.GetNewClosure())
    [void]$Form.Window.ShowDialog()
    return $script:FormSaved
}

function Read-FormDate($Form, [string]$Key, [string]$Name, [switch]$Required) {
    <# The date in a date box: @{ Ok; Day; Error }. #>
    $t = $Form.Fields[$Key].Text.Trim()
    if (-not $t) {
        if ($Required) { return @{ Ok = $false; Error = "Type the $Name." } }
        return @{ Ok = $true; Day = $null }
    }
    $d = ConvertTo-Day $t
    if ($null -eq $d) { return @{ Ok = $false; Error = "The $Name isn't a date I know. Try 12/3/2027." } }
    return @{ Ok = $true; Day = $d }
}

# --- Car -------------------------------------------------------------------
function Show-CarForm($Car) {
    $isNew = -not $Car
    $f = New-Form $(if ($isNew) { 'Add a car' } else { "Edit $($Car.name)" }) 600 $(if ($isNew) { 'Add car' } else { 'Save' })
    $cols = New-TwoColumns $f
    [void](Add-FormText $f 'name' 'Name you know it by' $(if ($Car) { $Car.name }) 'Such as Blue Focus, The van or Sam''s car' $cols[0])
    [void](Add-FormText $f 'model' 'Make and model (if you like)' $(if ($Car) { $Car.model }) 'Such as Ford Focus 1.0 Titanium' $cols[1])
    $cols = New-TwoColumns $f
    [void](Add-FormText $f 'reg' 'Registration (if you like)' $(if ($Car) { $Car.reg }) 'Kept on this PC only. Copied for you when a GOV.UK link opens.' $cols[0])
    [void](Add-FormText $f 'notes' 'Notes' $(if ($Car) { $Car.notes }) 'Anything worth keeping: tyre sizes, the oil it takes, where the locking wheel nut is' $cols[1])
    # The main dates, on Add car and Edit car alike. Editing shows the dates the car has now.
    $mainKinds = 'MOT', 'Road tax', 'Insurance', 'Service', 'Breakdown cover'
    $labels = @{ 'MOT' = @('MOT due', 'When the MOT runs out.'); 'Road tax' = @('Road tax due', 'When the tax runs out.'); 'Insurance' = @('Insurance renews', 'The renewal date.')
                 'Service' = @('Service due', 'When the next service is due.'); 'Breakdown cover' = @('Breakdown cover renews', 'The renewal date.') }
    $existing = @{}
    if ($Car) {
        foreach ($k in $mainKinds) {
            $existing[$k] = @($script:Data.reminders | Where-Object { $_.carId -eq $Car.id -and $_.kind -eq $k } | Sort-Object { if ($_.due) { $_.due } else { '9999' } }) | Select-Object -First 1
        }
    }
    Add-FormHeading $f $(if ($isNew) { 'Dates you know (leave any you don''t empty)' } else { 'Dates (type or change any; Add reminder on the main window adds others)' })
    for ($i = 0; $i -lt $mainKinds.Count; $i += 2) {
        $cols = New-TwoColumns $f
        foreach ($j in 0, 1) {
            if ($i + $j -ge $mainKinds.Count) { break }
            $k = $mainKinds[$i + $j]
            $now = if ($existing[$k]) { ConvertFrom-IsoDay $existing[$k].due } else { $null }
            [void](Add-FormDate $f $k $labels[$k][0] $now $labels[$k][1] $cols[$j])
        }
    }
    if (-not $isNew) {
        $note = New-Object Windows.Controls.TextBlock
        $note.TextWrapping = 'Wrap'; $note.FontSize = 12; $note.Margin = '0,12,0,0'; $note.Foreground = Get-Brush 'Soft'
        $note.Text = 'Emptying a box here doesn''t take the date off: pick it in the list and click Remove for that.'
        [void]$f.Host.Children.Add($note)
    }
    $saved = Show-Form $f {
        $name = $f.Fields.name.Text.Trim()
        if (-not $name) { return 'Give the car a name you know it by.' }
        $other = $script:Data.cars | Where-Object { $_.name -eq $name -and (-not $Car -or $_.id -ne $Car.id) }
        if ($other) { return "There's already a car called $name. Pick another name." }
        $dates = [ordered]@{}
        foreach ($k in $mainKinds) {
            $r = Read-FormDate $f $k "$($labels[$k][0]) date"
            if (-not $r.Ok) { return $r.Error }
            if ($null -ne $r.Day) { $dates[$k] = $r.Day }
        }
        $c = if ($Car) { $Car } else { [pscustomobject]@{ id = (New-Id); name = ''; model = ''; reg = ''; notes = ''; added = (Format-Iso (Get-Today)) } }
        $c.name = $name
        $c.model = $f.Fields.model.Text.Trim()
        $c.reg = ($f.Fields.reg.Text.Trim() -replace '\s+', ' ').ToUpperInvariant()
        $c.notes = $f.Fields.notes.Text.Trim()
        if ($isNew) { $script:Data.cars = @($script:Data.cars) + $c }
        foreach ($k in $dates.Keys) {
            if ($existing[$k]) { $existing[$k].due = Format-Iso $dates[$k]; continue }   # a date it has: changed
            $kd = $script:Kinds[$k]
            $script:Data.reminders = @($script:Data.reminders) + [pscustomobject]@{
                id = (New-Id); carId = $c.id; kind = $k; title = $k; due = (Format-Iso $dates[$k]); repeat = $kd.Repeat; warnDays = $kd.Warn; company = ''; cost = ''; notes = '' }
        }
        Save-CarData
        $script:SelectedCar = $c.id
        return $null
    }
    return $saved
}

# --- Reminder ----------------------------------------------------------------
function Show-ReminderForm($Rem, [string]$CarId) {
    $isNew = -not $Rem
    if (-not @($script:Data.cars).Count) { [void](Show-AppMessage 'Add a car first: the reminders belong to a car.'); return $false }
    $carNow = if ($Rem) { $Rem.carId } elseif ($CarId) { $CarId } else { @($script:Data.cars)[0].id }
    $f = New-Form $(if ($isNew) { 'Add a reminder' } else { "Edit $($Rem.title)" }) 600 $(if ($isNew) { 'Add reminder' } else { 'Save' })
    $cols = New-TwoColumns $f
    $carItems = @($script:Data.cars | Sort-Object name | ForEach-Object { @{ Text = $_.name; Value = $_.id } })
    [void](Add-FormCombo $f 'car' 'Car' $carItems $carNow $cols[0])
    $kindItems = @($script:Kinds.Keys | ForEach-Object { @{ Text = $_; Value = $_ } })
    $kindCombo = Add-FormCombo $f 'kind' 'What it is' $kindItems $(if ($Rem) { $Rem.kind } else { 'MOT' }) $cols[1]
    $cols = New-TwoColumns $f
    [void](Add-FormText $f 'title' 'Name' $(if ($Rem) { $Rem.title } else { 'MOT' }) 'What the list calls it, such as Insurance or Cambelt change' $cols[0])
    [void](Add-FormDate $f 'due' 'Due' $(if ($Rem) { ConvertFrom-IsoDay $Rem.due }) 'When it runs out or is due.' $cols[1])
    $cols = New-TwoColumns $f
    $repeatItems = @($script:Repeats.Keys | ForEach-Object { @{ Text = $script:Repeats[$_]; Value = $_ } })
    $start = if ($Rem) { $Rem.repeat } else { 12 }
    [void](Add-FormCombo $f 'repeat' 'Comes round' $repeatItems $start $cols[0])
    [void](Add-FormText $f 'warn' 'Warn me this many days before' $(if ($Rem) { "$($Rem.warnDays)" } else { '30' }) 'It shows in Coming up (amber) from then' $cols[1])
    $cols = New-TwoColumns $f
    [void](Add-FormText $f 'company' 'Company or garage (if you like)' $(if ($Rem) { $Rem.company }) $null $cols[0])
    [void](Add-FormText $f 'cost' 'Cost (if you like)' $(if ($Rem) { Format-Money $Rem.cost }) 'What it costs, such as 54.85' $cols[1])
    [void](Add-FormText $f 'notes' 'Notes' $(if ($Rem) { $Rem.notes }) 'Policy number, phone number, anything worth keeping')

    # A new reminder: picking what it is fills in the name, how often and the warning (until they're changed).
    if ($isNew) {
        $kindCombo.Tag = $f
        $kindCombo.Add_SelectionChanged({
                $fm = $this.Tag
                $k = [string](Get-ComboValue $this)
                $kd = $script:Kinds[$k]
                if (-not $kd) { return }
                $t = $fm.Fields.title
                if (-not $t.Text.Trim() -or $script:Kinds.Contains($t.Text.Trim())) { $t.Text = $(if ($k -eq 'Other') { '' } else { $k }) }
                foreach ($ci in $fm.Fields.repeat.Items) { if ([int]$ci.Tag -eq $kd.Repeat) { $fm.Fields.repeat.SelectedItem = $ci } }
                $fm.Fields.warn.Text = "$($kd.Warn)"
                if ($k -eq 'Other') { [void]$t.Focus() }
            })
    }
    $saved = Show-Form $f {
        $title = $f.Fields.title.Text.Trim()
        if (-not $title) { return 'Give it a name, such as Cambelt change.' }
        $r = Read-FormDate $f 'due' 'due date'
        if (-not $r.Ok) { return $r.Error }
        $warn = 0
        $wt = $f.Fields.warn.Text.Trim()
        if (-not $wt) { $warn = 30 } elseif (-not [int]::TryParse($wt, [ref]$warn) -or $warn -lt 0 -or $warn -gt 365) { return 'Warn me: type a number of days from 0 to 365.' }
        $ct = $f.Fields.cost.Text.Trim()
        $cost = ConvertTo-Money $ct
        if ($ct -and $null -eq $cost) { return 'The cost isn''t a number I know. Try 54.85.' }
        $x = if ($Rem) { $Rem } else { [pscustomobject]@{ id = (New-Id); carId = ''; kind = ''; title = ''; due = ''; repeat = 12; warnDays = 30; company = ''; cost = ''; notes = '' } }
        $x.carId = [string](Get-ComboValue $f.Fields.car)
        $x.kind = [string](Get-ComboValue $f.Fields.kind)
        $x.title = $title
        $x.due = Format-Iso $r.Day
        $x.repeat = [int](Get-ComboValue $f.Fields.repeat)
        $x.warnDays = $warn
        $x.company = $f.Fields.company.Text.Trim()
        $x.cost = if ($null -ne $cost) { $cost.ToString($script:GB) } else { '' }
        $x.notes = $f.Fields.notes.Text.Trim()
        if (-not $Rem) { $script:Data.reminders = @($script:Data.reminders) + $x }
        Save-CarData
        return $null
    }
    return $saved
}

# --- Done ----------------------------------------------------------------------
function Show-DoneForm($Rem) {
    $car = Get-Car $Rem.carId
    $due = ConvertFrom-IsoDay $Rem.due
    $intro = "$($Rem.title) for $(Get-CarLabel $car)" + $(if ($due) { ', due ' + (Format-Day $due -Long) } else { '' }) + '.'
    $f = New-Form "Done: $($Rem.title)" 600 'Mark as done' $intro
    $cols = New-TwoColumns $f
    $doneBox = Add-FormDate $f 'done' 'Done on' (Get-Today) 'The day it was done.' $cols[0]
    $nextBox = Add-FormDate $f 'next' 'Next due' (Get-NextDue $Rem (Get-Today)) 'Empty: it won''t come round again, so it leaves the list.' $cols[1]
    $cols = New-TwoColumns $f
    [void](Add-FormText $f 'cost' 'Cost (if you like)' (Format-Money $Rem.cost) 'What it cost this time' $cols[0])
    [void](Add-FormText $f 'company' 'Company or garage (if you like)' $Rem.company $null $cols[1])
    $cols = New-TwoColumns $f
    [void](Add-FormText $f 'mileage' 'Mileage (if you like)' '' 'The miles on the clock' $cols[0])
    [void](Add-FormText $f 'notes' 'Notes' '' 'Such as advisories, what was done, a policy number' $cols[1])
    $hint = New-Object Windows.Controls.TextBlock
    $hint.TextWrapping = 'Wrap'; $hint.FontSize = 12; $hint.Margin = '0,14,0,0'; $hint.Foreground = Get-Brush 'Soft'
    $hint.Text = if ($Rem.kind -eq 'MOT') { 'Next due follows the MOT rule: done up to a month (less a day) before it runs out, it keeps its date; otherwise a year (less a day) from the test.' } elseif ($Rem.kind -eq 'Service') { 'Next due is counted from the day it was done.' } else { 'Next due is counted on from the date it was due.' }
    [void]$f.Host.Children.Add($hint)

    # Next due follows Done on, until Next due is changed by hand.
    $doneBox.Tag['Rem'] = $Rem; $doneBox.Tag['Next'] = $nextBox; $doneBox.Tag['Auto'] = $nextBox.Text
    $doneBox.Add_TextChanged({
            $tg = $this.Tag
            if ($tg.Next.Text -ne $tg.Auto) { return }
            $d = ConvertTo-Day $this.Text
            if ($null -eq $d) { return }
            $n = Get-NextDue $tg.Rem $d
            $tg.Auto = if ($null -ne $n) { $n.ToString('d/M/yyyy', $script:GB) } else { '' }
            $tg.Next.Text = $tg.Auto
        })
    $saved = Show-Form $f {
        $d = Read-FormDate $f 'done' 'day it was done' -Required
        if (-not $d.Ok) { return $d.Error }
        if ($d.Day -gt (Get-Today)) { return 'Done on can''t be after today.' }
        $n = Read-FormDate $f 'next' 'next due date'
        if (-not $n.Ok) { return $n.Error }
        if ($null -ne $n.Day -and $n.Day -le $d.Day) { return 'Next due should be after the day it was done.' }
        $ct = $f.Fields.cost.Text.Trim()
        $cost = ConvertTo-Money $ct
        if ($ct -and $null -eq $cost) { return 'The cost isn''t a number I know. Try 54.85.' }
        $miles = ($f.Fields.mileage.Text.Trim() -replace '[,\s]|miles?$', '')
        if ($miles -and $miles -notmatch '^\d{1,7}$') { return 'Mileage: type the number of miles, such as 48,210.' }
        $company = $f.Fields.company.Text.Trim()
        $script:Data.history = @($script:Data.history) + [pscustomobject]@{
            id = (New-Id); carId = $Rem.carId; kind = $Rem.kind; title = $Rem.title; due = $Rem.due; doneOn = (Format-Iso $d.Day)
            cost = $(if ($null -ne $cost) { $cost.ToString($script:GB) } else { '' }); company = $company; mileage = $miles; notes = $f.Fields.notes.Text.Trim() }
        if ($null -ne $n.Day) {
            $Rem.due = Format-Iso $n.Day
            $Rem.company = $company
            if ($null -ne $cost) { $Rem.cost = $cost.ToString($script:GB) }
            $script:DoneSay = "$($Rem.title) marked as done. Next due $(Format-Day $n.Day)."
        } else {
            $script:Data.reminders = @($script:Data.reminders | Where-Object { $_.id -ne $Rem.id })
            $script:DoneSay = "$($Rem.title) marked as done. It won't come round again, so it's left the list (it's on the Done tab)."
        }
        Save-CarData
        return $null
    }
    return $saved
}
#endregion FORMS

#region SIGN-IN, CALENDAR, BACKUP
# ---------------------------------------------------------------------------
#  The sign-in check: a "Car Reminders check" shortcut in the Startup folder
#  that runs this script with -Check.
# ---------------------------------------------------------------------------
$script:StartupLink = Join-Path ([Environment]::GetFolderPath('Startup')) 'Car Reminders check.lnk'

function Set-SignInCheck([bool]$On) {
    if (-not $On) {
        if (Test-Path -LiteralPath $script:StartupLink) { Remove-Item -LiteralPath $script:StartupLink -Force }
        return
    }
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $conhost = Join-Path $env:SystemRoot 'System32\conhost.exe'
    $psArgs = "-NoProfile -ExecutionPolicy Bypass -STA -File `"$PSCommandPath`" -Check"
    $sh = New-Object -ComObject WScript.Shell
    try {
        $lnk = $sh.CreateShortcut($script:StartupLink)
        # conhost --headless (no console window at all) on Windows 11; hidden PowerShell before that.
        if ([Environment]::OSVersion.Version.Build -ge 22000 -and (Test-Path -LiteralPath $conhost)) {
            $lnk.TargetPath = $conhost; $lnk.Arguments = "--headless `"$ps`" $psArgs"; $lnk.WindowStyle = 1
        } else {
            $lnk.TargetPath = $ps; $lnk.Arguments = "-WindowStyle Hidden $psArgs"; $lnk.WindowStyle = 7
        }
        $lnk.WorkingDirectory = $script:ProgramDir
        $lnk.Description = 'Car Reminders: shows anything overdue or due soon when you sign in'
        $ico = Join-Path $script:AssetsDir 'Car-Reminders.ico'
        if (Test-Path -LiteralPath $ico) { $lnk.IconLocation = "$ico,0" }
        $lnk.Save()
    } finally { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($sh) }
}

function ConvertTo-IcsText([string]$Text) {
    return ($Text -replace '\\', '\\' -replace ';', '\;' -replace ',', '\,' -replace "`r?`n", '\n')
}

function Write-CalendarFile([string]$Path) {
    <# Every date as an all-day event, with an alarm at its warning time (and one on the day), in an .ics file.
       Returns how many dates were saved. #>
    $rems = @($script:Data.reminders | Where-Object { $_.due })
    $stamp = (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ')
    $sb = New-Object Text.StringBuilder
    $add = { param($l) [void]$sb.Append($l).Append("`r`n") }
    & $add 'BEGIN:VCALENDAR'; & $add 'VERSION:2.0'; & $add 'PRODID:-//jason4bury//Car Reminders//EN'; & $add 'CALSCALE:GREGORIAN'; & $add 'METHOD:PUBLISH'
    $count = 0
    foreach ($r in $rems) {
        $due = ConvertFrom-IsoDay $r.due
        if ($null -eq $due) { continue }
        $count++
        $car = Get-Car $r.carId
        $what = "$($r.title) due ($(Get-CarLabel $car))"
        $desc = @("$($r.title) for $(Get-CarLabel $car)$(if ($car.reg) { " ($($car.reg))" })", $(if ($r.company) { "Company: $($r.company)" }), $(if ($r.cost) { "Cost last time: $(Format-Money $r.cost)" }), $(if ($r.notes) { $r.notes }), 'From Car Reminders') | Where-Object { $_ }
        $warn = 30; [void][int]::TryParse("$($r.warnDays)", [ref]$warn)
        & $add 'BEGIN:VEVENT'
        & $add "UID:$($r.id)-$($r.due)@car-reminders"
        & $add "DTSTAMP:$stamp"
        & $add "DTSTART;VALUE=DATE:$($due.ToString('yyyyMMdd'))"
        & $add "DTEND;VALUE=DATE:$($due.AddDays(1).ToString('yyyyMMdd'))"
        & $add "SUMMARY:$(ConvertTo-IcsText $what)"
        & $add "DESCRIPTION:$(ConvertTo-IcsText ($desc -join "`n"))"
        & $add 'TRANSP:TRANSPARENT'
        foreach ($t in @($warn, 0) | Select-Object -Unique) {
            & $add 'BEGIN:VALARM'; & $add 'ACTION:DISPLAY'; & $add "DESCRIPTION:$(ConvertTo-IcsText $what)"
            & $add $(if ($t -gt 0) { "TRIGGER:-P$($t)D" } else { 'TRIGGER:PT9H' }); & $add 'END:VALARM'
        }
        & $add 'END:VEVENT'
    }
    & $add 'END:VCALENDAR'
    [IO.File]::WriteAllText($Path, $sb.ToString(), (New-Object Text.UTF8Encoding $false))
    return $count
}

function Save-Calendar {
    if (-not @($script:Data.reminders | Where-Object { $_.due }).Count) { [void](Show-AppMessage 'There are no dates to save yet.'); return }
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Title = 'Save the dates to a calendar file'
    $dlg.Filter = 'Calendar file (*.ics)|*.ics'
    $dlg.FileName = 'Car Reminders.ics'
    $dlg.InitialDirectory = [Environment]::GetFolderPath('MyDocuments')
    if (-not $dlg.ShowDialog($script:Window)) { return }
    $n = Write-CalendarFile $dlg.FileName
    Set-Status "Saved $n date$(if ($n -ne 1) { 's' }) to $($dlg.FileName). Open it with your calendar to add them." 'Good'
}

function Save-Backup {
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Title = 'Back up Car Reminders'
    $dlg.Filter = 'Zip file (*.zip)|*.zip'
    $dlg.FileName = 'Car Reminders backup {0}.zip' -f (Get-Today).ToString('yyyy-MM-dd')
    $dlg.InitialDirectory = [Environment]::GetFolderPath('MyDocuments')
    if (-not $dlg.ShowDialog()) { return $null }
    Save-CarData; Save-AppSetting
    if (Test-Path -LiteralPath $dlg.FileName) { Remove-Item -LiteralPath $dlg.FileName -Force }
    $zip = [IO.Compression.ZipFile]::Open($dlg.FileName, 'Create')
    try {
        foreach ($p in $script:DataPath, $script:SettingsPath) {
            if (Test-Path -LiteralPath $p) { [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $p, (Split-Path -Leaf $p)) }
        }
    } finally { $zip.Dispose() }
    return "Backed up to $($dlg.FileName)."
}

function Restore-Backup {
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = 'Restore a Car Reminders backup'
    $dlg.Filter = 'Zip file (*.zip)|*.zip'
    $dlg.InitialDirectory = [Environment]::GetFolderPath('MyDocuments')
    if (-not $dlg.ShowDialog()) { return $null }
    $zip = [IO.Compression.ZipFile]::OpenRead($dlg.FileName)
    try {
        $entry = $zip.Entries | Where-Object { $_.FullName -eq 'cars.json' } | Select-Object -First 1
        if (-not $entry) { return 'That zip isn''t a Car Reminders backup (it has no cars.json).' }
        $reader = New-Object IO.StreamReader ($entry.Open())
        try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
    } finally { $zip.Dispose() }
    try { $j = $text | ConvertFrom-Json } catch { Write-AppLog "The list in the backup couldn't be read: $($_.Exception.Message)"; return 'The list in that backup couldn''t be read.' }
    $n = @($j.cars | Where-Object { $_ }).Count
    if (-not (Show-AppMessage "Put back the backup with $n car(s)? Your list now is kept as a copy first." 'Restore' 'Restore' 'Cancel')) { return $null }
    if (Test-Path -LiteralPath $script:DataPath) {
        Copy-Item -LiteralPath $script:DataPath -Destination (Join-Path $script:DataDir ('cars (before restore {0}).json' -f (Get-Date).ToString('yyyy-MM-dd HHmmss')))
    }
    [IO.File]::WriteAllText($script:DataPath, $text, (New-Object Text.UTF8Encoding $false))
    [void](Import-CarData)
    $script:SelectedCar = ''
    Update-View
    return "Restored $n car(s) from $(Split-Path -Leaf $dlg.FileName)."
}
#endregion SIGN-IN, CALENDAR, BACKUP

#region SETTINGS
$script:SettingsXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="580" SizeToContent="Height" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="14" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <StackPanel Margin="22,8,22,16">
    <TextBlock Text="Look" Style="{StaticResource Section}"/>
    <StackPanel Orientation="Horizontal">
      <RadioButton x:Name="StLight" Content="Light" GroupName="Look" Margin="0,4,22,0"/>
      <RadioButton x:Name="StDark" Content="Dark" GroupName="Look" Margin="0,4,22,0"/>
      <RadioButton x:Name="StSystem" Content="The same as Windows" GroupName="Look" Margin="0,4,0,0"/>
    </StackPanel>
    <TextBlock Text="The look is used the next time the app starts." Foreground="{Soft}" FontSize="12" Margin="0,10,0,0"/>
    <TextBlock Text="Reminders" Style="{StaticResource Section}"/>
    <CheckBox x:Name="StSignIn" Content="Check when I sign in to Windows, and show me anything overdue or due soon" Margin="0,4,0,0"/>
    <TextBlock Text="Nothing shows if nothing's due. This puts a Car Reminders check shortcut in your Startup folder." Foreground="{Soft}" FontSize="12" Margin="28,6,0,0" TextWrapping="Wrap"/>
    <TextBlock Text="Backup" Style="{StaticResource Section}"/>
    <WrapPanel>
      <Button x:Name="BtnBackup" Content="Backup..." Style="{StaticResource Small}" Margin="0,0,6,6" ToolTip="Save your cars, dates, history and settings as one zip"/>
      <Button x:Name="BtnRestore" Content="Restore..." Style="{StaticResource Small}" Margin="0,0,6,6" ToolTip="Put a backup back (your list now is kept as a copy first)"/>
    </WrapPanel>
    <DockPanel Margin="0,18,0,0">
      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
        <Button x:Name="BtnSave" Content="Save" Style="{StaticResource Accent}" MinWidth="90" IsDefault="True"/>
        <Button x:Name="BtnClose" Content="Close" MinWidth="90" Margin="0" IsCancel="True"/>
      </StackPanel>
      <TextBlock x:Name="StMessage" VerticalAlignment="Center" TextWrapping="Wrap" Margin="0,0,12,0"/>
    </DockPanel>
  </StackPanel>
</Window>
'@

function Show-Settings {
    <# Settings: stays open after Save (house rule); Close shuts it. #>
    $w = New-XamlWindow $script:SettingsXaml $script:Window
    $w.Title = 'Settings'
    $f = @{}
    foreach ($n in 'StLight', 'StDark', 'StSystem', 'StSignIn', 'StMessage', 'BtnSave', 'BtnClose', 'BtnBackup', 'BtnRestore') { $f[$n] = $w.FindName($n) }
    switch ($script:Settings.Look) { 'Dark' { $f.StDark.IsChecked = $true } 'Light' { $f.StLight.IsChecked = $true } default { $f.StSystem.IsChecked = $true } }
    $f.StSignIn.IsChecked = ($script:Settings.SignInCheck -eq 'True')
    $say = { param([string]$Text, [string]$Tone = 'Good') $f.StMessage.Foreground = Get-Brush $Tone; $f.StMessage.Text = $Text }
    foreach ($b in $f.StLight, $f.StDark, $f.StSystem, $f.StSignIn) { $b.Add_Click({ $f.StMessage.Text = '' }) }
    $f.BtnClose.Add_Click({ $w.Close() })
    $f.BtnBackup.Add_Click({ try { $m = Save-Backup; if ($m) { & $say $m } } catch { Write-AppLog "Backup: $($_.Exception.Message)"; & $say "Couldn't back up: $($_.Exception.Message)" 'Bad' } })
    $f.BtnRestore.Add_Click({ try { $m = Restore-Backup; if ($m) { & $say $m $(if ($m -like 'Restored*') { 'Good' } else { 'Bad' }) } } catch { Write-AppLog "Restore: $($_.Exception.Message)"; & $say "Couldn't restore: $($_.Exception.Message)" 'Bad' } })
    $f.BtnSave.Add_Click({
            $script:Settings.Look = if ($f.StDark.IsChecked) { 'Dark' } elseif ($f.StLight.IsChecked) { 'Light' } else { 'System' }
            $on = [bool]$f.StSignIn.IsChecked
            try {
                Set-SignInCheck $on
                $script:Settings.SignInCheck = [string]$on
            } catch {
                Write-AppLog "Sign-in check: $($_.Exception.Message)"
                & $say "Couldn't change the sign-in check: $($_.Exception.Message)" 'Bad'
                return
            }
            Save-AppSetting
            & $say $(if ($script:Settings.Look -ne $script:StartLook) { 'Saved. The new look is used the next time the app starts.' } else { 'Saved.' })
        })
    [void]$w.ShowDialog()
}
#endregion SETTINGS

#region SCREEN
# ---------------------------------------------------------------------------
#  Main window: cars on the left, Coming up / All / Done on the right
# ---------------------------------------------------------------------------
$mainXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="1440" Height="960" MinWidth="980" MinHeight="600" WindowStartupLocation="CenterScreen"
        FontFamily="Segoe UI" FontSize="14" Background="{Page}" Foreground="{Ink}">
  <Window.Resources>
STYLES
    <Style x:Key="TabPill" TargetType="RadioButton">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Margin" Value="0,0,6,0"/><Setter Property="FontSize" Value="14"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
        <Border x:Name="B" Background="Transparent" BorderBrush="{Line}" BorderThickness="1" CornerRadius="16" Padding="16,6"><ContentPresenter VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger>
          <Trigger Property="IsChecked" Value="True">
            <Setter TargetName="B" Property="Background" Value="{Fill}"/><Setter TargetName="B" Property="BorderBrush" Value="{Fill}"/>
            <Setter Property="Foreground" Value="{AccentInk}"/>
          </Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <DockPanel x:Name="Root">
    <Border DockPanel.Dock="Top" Background="{Card}" BorderBrush="{Line}" BorderThickness="0,0,0,1" Padding="18,12">
      <DockPanel>
        <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
          <Button x:Name="BtnCalendar" Content="Save to calendar..." ToolTip="Save every date to a calendar file (.ics) for Outlook, Windows Calendar or your phone"/>
          <Button x:Name="BtnAddRem" Content="Add reminder" ToolTip="Add a date to remember for the car picked on the left"/>
          <Button x:Name="BtnAddCar" Content="+ Add car" Style="{StaticResource Accent}" Margin="0"/>
        </StackPanel>
        <StackPanel Orientation="Horizontal">
          <Image x:Name="ImgLogo" Width="34" Height="34" Margin="0,0,12,0" RenderOptions.BitmapScalingMode="HighQuality"/>
          <StackPanel VerticalAlignment="Center">
            <TextBlock Text="Car Reminders" FontSize="20" FontWeight="SemiBold"/>
            <TextBlock x:Name="TxtSummary" Foreground="{Soft}" FontSize="12"/>
          </StackPanel>
        </StackPanel>
      </DockPanel>
    </Border>
    <Border DockPanel.Dock="Bottom" Background="{Card}" BorderBrush="{Line}" BorderThickness="0,1,0,0" Padding="18,10">
      <DockPanel VerticalAlignment="Center">
        <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
          <Button x:Name="BtnSettings" Content="Settings" Style="{StaticResource Small}"/>
          <Button x:Name="BtnHelp" Content="Help" Style="{StaticResource Small}"/>
          <Button x:Name="BtnAbout" Content="About" Style="{StaticResource Small}" Margin="0"/>
        </StackPanel>
        <TextBlock x:Name="TxtStatus" VerticalAlignment="Center" TextTrimming="CharacterEllipsis" Foreground="{Soft}" Margin="0,0,16,0"/>
      </DockPanel>
    </Border>
    <Grid Margin="16,14,16,14">
      <Grid.ColumnDefinitions><ColumnDefinition Width="320"/><ColumnDefinition Width="14"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>

      <!-- Cars -->
      <Border Style="{StaticResource Card}">
        <DockPanel Margin="14,4,14,14">
          <TextBlock DockPanel.Dock="Top" Text="Cars" Style="{StaticResource Section}" Margin="4,14,0,8"/>
          <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" Margin="0,10,0,0">
            <Button x:Name="BtnEditCar" Content="Edit car" Style="{StaticResource Small}" IsEnabled="False"/>
            <Button x:Name="BtnRemoveCar" Content="Remove car" Style="{StaticResource Small}" IsEnabled="False" Margin="0"/>
          </StackPanel>
          <ListBox x:Name="LstCars" BorderThickness="0" Background="Transparent" ScrollViewer.HorizontalScrollBarVisibility="Disabled">
            <ListBox.ItemTemplate><DataTemplate>
              <DockPanel Margin="0,3">
                <Border DockPanel.Dock="Right" CornerRadius="10" Padding="8,2" Margin="8,0,0,0" VerticalAlignment="Center" Background="{Binding BadgeBack}">
                  <TextBlock Text="{Binding Badge}" FontSize="11.5" FontWeight="SemiBold" Foreground="{Binding BadgeInk}"/>
                </Border>
                <StackPanel>
                  <TextBlock Text="{Binding Name}" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
                  <TextBlock Text="{Binding Sub}" Foreground="{Soft}" FontSize="12" TextTrimming="CharacterEllipsis"/>
                </StackPanel>
              </DockPanel>
            </DataTemplate></ListBox.ItemTemplate>
          </ListBox>
        </DockPanel>
      </Border>

      <!-- Reminders -->
      <Border Grid.Column="2" Style="{StaticResource Card}">
        <DockPanel Margin="18,14,16,14">
          <DockPanel DockPanel.Dock="Top">
            <StackPanel DockPanel.Dock="Left" Orientation="Horizontal">
              <RadioButton x:Name="TabComing" Style="{StaticResource TabPill}" GroupName="Tabs" IsChecked="True" ToolTip="What's overdue or due within its warning time"><TextBlock x:Name="TabComingText" Text="Coming up"/></RadioButton>
              <RadioButton x:Name="TabAll" Style="{StaticResource TabPill}" GroupName="Tabs" ToolTip="Every date, soonest first"><TextBlock x:Name="TabAllText" Text="All"/></RadioButton>
              <RadioButton x:Name="TabDone" Style="{StaticResource TabPill}" GroupName="Tabs" ToolTip="Everything marked as done, newest first"><TextBlock x:Name="TabDoneText" Text="Done"/></RadioButton>
            </StackPanel>
            <Button x:Name="BtnClearFind" DockPanel.Dock="Right" Content="Clear" Style="{StaticResource Small}" Margin="8,0,0,0" IsEnabled="False" ToolTip="Empty the Find box"/>
            <Grid Width="280" HorizontalAlignment="Right">
              <TextBox x:Name="TxtFind" Height="32" ToolTip="Look through the names, cars, companies and notes (Ctrl+F)"/>
              <StackPanel x:Name="TxtFindHint" Orientation="Horizontal" Margin="11,0,0,0" VerticalAlignment="Center" IsHitTestVisible="False">
                <TextBlock Text="&#xE721;" FontFamily="Segoe MDL2 Assets" FontSize="12" Foreground="{Soft}" VerticalAlignment="Center" Margin="0,1,8,0"/>
                <TextBlock Text="Find" Foreground="{Soft}" VerticalAlignment="Center"/>
              </StackPanel>
            </Grid>
          </DockPanel>
          <TextBlock x:Name="TxtShowing" DockPanel.Dock="Top" Foreground="{Soft}" FontSize="12.5" Margin="2,12,0,6"/>
          <StackPanel x:Name="PnlActions" DockPanel.Dock="Bottom" Orientation="Horizontal" Margin="0,12,0,0">
            <Button x:Name="BtnDone" Content="Done..." Style="{StaticResource Accent}" IsEnabled="False" ToolTip="Mark it as done and move it on to the next date (D)"/>
            <Button x:Name="BtnEdit" Content="Edit..." IsEnabled="False" ToolTip="Change it (Enter)"/>
            <Button x:Name="BtnRemove" Content="Remove" IsEnabled="False" ToolTip="Take it off the list (Delete)"/>
            <Button x:Name="BtnLink" IsEnabled="False" Visibility="Collapsed"/>
          </StackPanel>
          <Grid>
            <ListBox x:Name="LstRows" BorderThickness="0" Background="Transparent" ScrollViewer.HorizontalScrollBarVisibility="Disabled">
              <ListBox.ContextMenu>
                <ContextMenu>
                  <MenuItem x:Name="MnuDone" Header="Done..."/>
                  <MenuItem x:Name="MnuEdit" Header="Edit..."/>
                  <MenuItem x:Name="MnuLink"/>
                  <MenuItem x:Name="MnuRemove" Header="Remove"/>
                </ContextMenu>
              </ListBox.ContextMenu>
              <ListBox.ItemTemplate><DataTemplate>
                <Grid Margin="0,4">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="5"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <Border CornerRadius="2" Background="{Binding Strip}"/>
                  <StackPanel Grid.Column="1" Margin="14,0,12,0" VerticalAlignment="Center">
                    <TextBlock TextTrimming="CharacterEllipsis"><Run Text="{Binding Title}" FontWeight="SemiBold" FontSize="15"/><Run Text="{Binding CarText}" Foreground="{Soft}"/></TextBlock>
                    <TextBlock Text="{Binding Sub}" Foreground="{Soft}" FontSize="12.5" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
                  </StackPanel>
                  <StackPanel Grid.Column="2" VerticalAlignment="Center" MinWidth="200">
                    <DockPanel>
                      <Border DockPanel.Dock="Right" CornerRadius="10" Padding="9,2" Margin="10,0,0,0" Background="{Binding ChipBack}" VerticalAlignment="Center">
                        <TextBlock Text="{Binding Chip}" FontSize="11.5" FontWeight="SemiBold" Foreground="{Binding ChipInk}"/>
                      </Border>
                      <TextBlock Text="{Binding DueText}" FontWeight="SemiBold" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                    </DockPanel>
                    <TextBlock Text="{Binding WhenText}" Foreground="{Binding WhenInk}" FontSize="12.5" HorizontalAlignment="Right" Margin="0,2,0,0"/>
                  </StackPanel>
                </Grid>
              </DataTemplate></ListBox.ItemTemplate>
            </ListBox>
            <StackPanel x:Name="PnlEmpty" VerticalAlignment="Center" HorizontalAlignment="Center" MaxWidth="460" Visibility="Collapsed">
              <TextBlock x:Name="TxtEmpty" FontSize="16" FontWeight="SemiBold" TextAlignment="Center" TextWrapping="Wrap"/>
              <TextBlock x:Name="TxtEmptySub" Foreground="{Soft}" TextAlignment="Center" TextWrapping="Wrap" Margin="0,6,0,0"/>
            </StackPanel>
          </Grid>
        </DockPanel>
      </Border>
    </Grid>
  </DockPanel>
</Window>
'@

function Set-Status([string]$Text, [string]$Tone = 'Soft') {
    $ui = $script:UI
    if (-not $ui) { return }
    $ui.TxtStatus.Text = $Text
    $ui.TxtStatus.Foreground = Get-Brush $Tone
}

function Invoke-Safely([scriptblock]$Action) {
    try { & $Action }
    catch {
        Write-AppLog "Error: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)"
        [void](Show-AppMessage "Something went wrong:`n`n$($_.Exception.Message)")
    }
}

function Set-ClipText([string]$Text) {
    <# The clipboard can be busy for a moment if another program is using it: try a few times. #>
    for ($n = 0; $n -lt 10; $n++) {
        try { [Windows.Clipboard]::SetDataObject($Text, $false) } catch { Write-Verbose "clipboard busy: $($_.Exception.Message)" }
        try { if ([Windows.Clipboard]::GetText() -ceq $Text) { return $true } } catch { Write-Verbose 'clipboard busy' }
        Start-Sleep -Milliseconds 40
    }
    return $false
}

# Colours for the states: the strip, the chip's background and its text.
function Get-StateLook([string]$State) {
    $key = switch ($State) { 'Overdue' { 'Bad' } 'Soon' { 'Warn' } 'OK' { 'Good' } default { 'Soft' } }
    $c = $script:Palette[$key]
    $back = if ($script:Dark) { Get-Mix $c $script:Palette.Card 0.22 } else { Get-Mix $c '#FFFFFF' 0.13 }
    return @{ Strip = $script:BrushConv.ConvertFromString($c); Back = $script:BrushConv.ConvertFromString($back); Ink = $script:BrushConv.ConvertFromString($c) }
}

function Get-CarCounts([string]$CarId) {
    $over = 0; $soon = 0
    foreach ($r in @($script:Data.reminders | Where-Object { -not $CarId -or $_.carId -eq $CarId })) {
        switch ((Get-Status $r).State) { 'Overdue' { $over++ } 'Soon' { $soon++ } }
    }
    return @{ Over = $over; Soon = $soon }
}

function Update-Cars {
    $ui = $script:UI
    $items = New-Object Collections.ArrayList
    $cars = @($script:Data.cars | Sort-Object name)
    $all = Get-CarCounts ''
    $mk = {
        param($id, $name, $sub, $counts, [int]$dates)
        $st = if ($counts.Over) { 'Overdue' } elseif ($counts.Soon) { 'Soon' } elseif ($dates) { 'OK' } else { 'None' }
        $lk = Get-StateLook $st
        $badge = if ($counts.Over) { "$($counts.Over) overdue" } elseif ($counts.Soon) { "$($counts.Soon) due soon" } elseif ($dates) { 'All OK' } else { 'No dates' }
        [pscustomobject]@{ Id = $id; Name = $name; Sub = $sub; Badge = $badge; BadgeBack = $lk.Back; BadgeInk = $lk.Ink }
    }
    [void]$items.Add((& $mk '' 'All cars' $(if ($cars.Count -eq 1) { '1 car' } else { "$($cars.Count) cars" }) $all @($script:Data.reminders).Count))
    foreach ($c in $cars) {
        $sub = @($c.model, $c.reg) | Where-Object { $_ }
        $n = @($script:Data.reminders | Where-Object { $_.carId -eq $c.id }).Count
        if (-not $sub) { $sub = @($(if ($n -eq 1) { '1 date' } else { "$n dates" })) }
        [void]$items.Add((& $mk $c.id $c.name ($sub -join $script:Dot) (Get-CarCounts $c.id) $n))
    }
    $script:CarsLoading = $true
    $ui.LstCars.ItemsSource = $items
    $sel = $items | Where-Object { $_.Id -eq $script:SelectedCar } | Select-Object -First 1
    if (-not $sel) { $sel = $items[0]; $script:SelectedCar = '' }
    $ui.LstCars.SelectedItem = $sel
    $script:CarsLoading = $false
    $ui.BtnEditCar.IsEnabled = [bool]$script:SelectedCar
    $ui.BtnRemoveCar.IsEnabled = [bool]$script:SelectedCar

    # The summary under the name.
    $parts = @($(if ($cars.Count -eq 1) { '1 car' } else { "$($cars.Count) cars" }))
    if ($all.Over) { $parts += "$($all.Over) overdue" }
    if ($all.Soon) { $parts += "$($all.Soon) due soon" }
    if (-not $all.Over -and -not $all.Soon -and $cars.Count) { $parts += 'nothing due soon' }
    $ui.TxtSummary.Text = $parts -join $script:Dot
}

function Get-Rows {
    <# The rows for the list: the tab, the car picked on the left and Find. #>
    $tab = $script:Tab
    $find = $script:UI.TxtFind.Text.Trim()
    $rows = New-Object Collections.ArrayList
    if ($tab -eq 'Done') {
        $hist = @($script:Data.history | Where-Object { -not $script:SelectedCar -or $_.carId -eq $script:SelectedCar })
        foreach ($h in ($hist | Sort-Object @{ Expression = { $_.doneOn }; Descending = $true })) {
            $car = Get-Car $h.carId
            $sub = @($(if ($h.company) { $h.company }), (Format-Money $h.cost), $(if ($h.mileage) { ('{0:N0} miles' -f [int]$h.mileage) }), $h.notes) | Where-Object { $_ }
            $text = "$($h.title) $(Get-CarLabel $car) $($h.company) $($h.notes)"
            if ($find -and $text -notlike "*$find*") { continue }
            $lk = Get-StateLook 'None'
            $done = ConvertFrom-IsoDay $h.doneOn; $due = ConvertFrom-IsoDay $h.due
            $when = if ($due) { 'was due ' + (Format-Day $due) } else { '' }
            [void]$rows.Add([pscustomobject]@{ Id = $h.id; IsHistory = $true; Rem = $h; Title = $h.title; CarText = $script:Dot + (Get-CarLabel $car)
                    Sub = $(if ($sub) { $sub -join $script:Dot } else { 'Done' }); Strip = $lk.Strip; Chip = 'Done'; ChipBack = $lk.Back; ChipInk = $lk.Ink
                    DueText = (Format-Day $done); WhenText = $when; WhenInk = (Get-Brush 'Soft') })
        }
        return , $rows
    }
    $list = foreach ($r in @($script:Data.reminders | Where-Object { -not $script:SelectedCar -or $_.carId -eq $script:SelectedCar })) {
        $st = Get-Status $r
        if ($tab -eq 'Coming' -and $st.State -notin 'Overdue', 'Soon') { continue }
        $car = Get-Car $r.carId
        $text = "$($r.title) $($r.kind) $(Get-CarLabel $car) $($car.reg) $($r.company) $($r.notes)"
        if ($find -and $text -notlike "*$find*") { continue }
        [pscustomobject]@{ R = $r; S = $st; Car = $car }
    }
    foreach ($x in @($list | Sort-Object @{ Expression = { $_.S.Days } }, @{ Expression = { $_.R.title } })) {
        $r = $x.R; $st = $x.S
        $lk = Get-StateLook $st.State
        $chip = switch ($st.State) { 'Overdue' { 'Overdue' } 'Soon' { 'Due soon' } 'OK' { 'OK' } default { 'No date' } }
        $when = if ($st.State -eq 'None') { 'no date yet' } elseif ($st.Days -lt 0) { "$(-$st.Days) day$(if (-$st.Days -ne 1) { 's' }) overdue" } else { Format-When $st.Days }
        if ($st.Days -eq -1) { $when = '1 day overdue' }
        $sub = @((Get-RepeatText $r.repeat), $(if ($r.company) { $r.company }), $(if ($r.cost) { (Format-Money $r.cost) + ' last time' }), $r.notes) | Where-Object { $_ }
        [void]$rows.Add([pscustomobject]@{ Id = $r.id; IsHistory = $false; Rem = $r; Title = $r.title; CarText = $script:Dot + (Get-CarLabel $x.Car)
                Sub = ($sub -join $script:Dot); Strip = $lk.Strip; Chip = $chip; ChipBack = $lk.Back; ChipInk = $lk.Ink
                DueText = $(if ($st.Due) { Format-Day $st.Due } else { '' }); WhenText = $when
                WhenInk = $(if ($st.State -in 'Overdue', 'Soon') { $lk.Ink } else { Get-Brush 'Soft' }) })
    }
    return , $rows
}

function Update-Rows {
    $ui = $script:UI
    $keep = if ($ui.LstRows.SelectedItem) { $ui.LstRows.SelectedItem.Id } else { $null }
    $rows = Get-Rows
    $ui.LstRows.ItemsSource = $rows
    if ($keep) { $ui.LstRows.SelectedItem = ($rows | Where-Object { $_.Id -eq $keep } | Select-Object -First 1) }

    # Counts on the tabs, for the car picked.
    $mine = @($script:Data.reminders | Where-Object { -not $script:SelectedCar -or $_.carId -eq $script:SelectedCar })
    $c = Get-CarCounts $script:SelectedCar
    $ui.TabComingText.Text = 'Coming up  ' + ($c.Over + $c.Soon)
    $ui.TabAllText.Text = 'All  ' + $mine.Count
    $ui.TabDoneText.Text = 'Done  ' + @($script:Data.history | Where-Object { -not $script:SelectedCar -or $_.carId -eq $script:SelectedCar }).Count

    $carName = if ($script:SelectedCar) { (Get-Car $script:SelectedCar).name } else { 'all cars' }
    $ui.TxtShowing.Text = switch ($script:Tab) {
        'Coming' { "Overdue and due soon for $carName, soonest first." }
        'All' { "Every date for $carName, soonest first." }
        default { "Done for $carName, newest first." }
    }
    $empty = $rows.Count -eq 0
    $ui.PnlEmpty.Visibility = if ($empty) { 'Visible' } else { 'Collapsed' }
    if ($empty) {
        if (-not @($script:Data.cars).Count) { $ui.TxtEmpty.Text = 'No cars yet'; $ui.TxtEmptySub.Text = 'Click + Add car, give it a name and type the dates you know: MOT, road tax, insurance and service.' }
        elseif ($ui.TxtFind.Text.Trim()) { $ui.TxtEmpty.Text = 'Nothing found'; $ui.TxtEmptySub.Text = "Nothing here matches `"$($ui.TxtFind.Text.Trim())`". Clear Find to see everything." }
        elseif ($script:Tab -eq 'Coming') { $ui.TxtEmpty.Text = 'Nothing due soon'; $ui.TxtEmptySub.Text = 'Nothing is overdue or within its warning time. All shows every date.' }
        elseif ($script:Tab -eq 'All') { $ui.TxtEmpty.Text = 'No dates yet'; $ui.TxtEmptySub.Text = 'Click Add reminder to add an MOT, road tax, insurance or anything else.' }
        else { $ui.TxtEmpty.Text = 'Nothing done yet'; $ui.TxtEmptySub.Text = 'When you mark a date as done, it''s kept here with the date, cost and mileage.' }
    }
    Update-Actions
}

function Update-Actions {
    $ui = $script:UI
    $row = $ui.LstRows.SelectedItem
    $has = [bool]$row
    $hist = $has -and $row.IsHistory
    $ui.BtnDone.IsEnabled = $has -and -not $hist
    $ui.BtnEdit.IsEnabled = $has -and -not $hist
    $ui.BtnRemove.IsEnabled = $has
    $ui.BtnDone.Visibility = if ($script:Tab -eq 'Done') { 'Collapsed' } else { 'Visible' }
    $ui.BtnEdit.Visibility = $ui.BtnDone.Visibility
    $ui.BtnRemove.Content = if ($script:Tab -eq 'Done') { 'Remove from history' } else { 'Remove' }
    $kd = if ($has -and -not $hist) { $script:Kinds[$row.Rem.kind] } else { $null }
    if ($kd -and $kd.Link) {
        $ui.BtnLink.Content = $kd.LinkText; $ui.BtnLink.IsEnabled = $true; $ui.BtnLink.Visibility = 'Visible'
        $ui.BtnLink.ToolTip = "Opens $($kd.Link) in your browser (the registration is copied first, if the car has one)"
        $ui.MnuLink.Header = $kd.LinkText; $ui.MnuLink.Visibility = 'Visible'
    } else { $ui.BtnLink.Visibility = 'Collapsed'; $ui.MnuLink.Visibility = 'Collapsed' }
    $ui.MnuDone.IsEnabled = $ui.BtnDone.IsEnabled; $ui.MnuEdit.IsEnabled = $ui.BtnEdit.IsEnabled; $ui.MnuRemove.IsEnabled = $has
    $ui.MnuDone.Visibility = $ui.BtnDone.Visibility; $ui.MnuEdit.Visibility = $ui.BtnDone.Visibility
}

function Update-View { Update-Cars; Update-Rows }

# --- Actions -------------------------------------------------------------------
function Get-PickedRow { return $script:UI.LstRows.SelectedItem }

function Invoke-Done {
    $row = Get-PickedRow
    if (-not $row -or $row.IsHistory) { return }
    $script:DoneSay = ''
    if (Show-DoneForm $row.Rem) { Update-View; Set-Status $script:DoneSay 'Good' }
}
function Invoke-Edit {
    $row = Get-PickedRow
    if (-not $row -or $row.IsHistory) { return }
    if (Show-ReminderForm $row.Rem) { Update-View; Set-Status "$($row.Rem.title) saved." 'Good' }
}
function Invoke-Remove {
    $row = Get-PickedRow
    if (-not $row) { return }
    if ($row.IsHistory) {
        if (-not (Show-AppMessage "Take `"$($row.Title)`" done on $($row.DueText) out of the history?" 'Remove' 'Remove' 'Cancel')) { return }
        $script:Data.history = @($script:Data.history | Where-Object { $_.id -ne $row.Id })
    } else {
        if (-not (Show-AppMessage "Remove `"$($row.Title)`" for $((Get-CarLabel (Get-Car $row.Rem.carId))) from the list? Its history stays on the Done tab." 'Remove' 'Remove' 'Cancel')) { return }
        $script:Data.reminders = @($script:Data.reminders | Where-Object { $_.id -ne $row.Id })
    }
    Save-CarData
    Update-View
    Set-Status "$($row.Title) removed."
}
function Invoke-Link {
    $row = Get-PickedRow
    if (-not $row -or $row.IsHistory) { return }
    $kd = $script:Kinds[$row.Rem.kind]
    if (-not $kd -or -not $kd.Link) { return }
    $car = Get-Car $row.Rem.carId
    $copied = $false
    if ($car.reg) { $copied = Set-ClipText ($car.reg -replace '\s', '') }
    Start-Process $kd.Link
    Set-Status $(if ($copied) { "Opened GOV.UK and copied $($car.reg): paste it into the page with Ctrl+V." } else { 'Opened GOV.UK in your browser.' })
}
function Invoke-RemoveCar {
    $car = Get-Car $script:SelectedCar
    if (-not $car) { return }
    $n = @($script:Data.reminders | Where-Object { $_.carId -eq $car.id }).Count
    $h = @($script:Data.history | Where-Object { $_.carId -eq $car.id }).Count
    $q = "Remove $($car.name)? Its $n date(s) and $h history entr$(if ($h -eq 1) { 'y' } else { 'ies' }) go too. (Settings > Backup first if you might want them back.)"
    if (-not (Show-AppMessage $q 'Remove car' 'Remove car' 'Cancel')) { return }
    $script:Data.cars = @($script:Data.cars | Where-Object { $_.id -ne $car.id })
    $script:Data.reminders = @($script:Data.reminders | Where-Object { $_.carId -ne $car.id })
    $script:Data.history = @($script:Data.history | Where-Object { $_.carId -ne $car.id })
    Save-CarData
    $script:SelectedCar = ''
    Update-View
    Set-Status "$($car.name) removed."
}
#endregion SCREEN

#region SIGN-IN-WINDOW
# ---------------------------------------------------------------------------
#  The sign-in check (-Check): a small window, only when something needs doing.
# ---------------------------------------------------------------------------
function Show-CheckWindow {
    <# Returns $true when Open Car Reminders was clicked. #>
    $due = foreach ($r in @($script:Data.reminders)) {
        $st = Get-Status $r
        if ($st.State -in 'Overdue', 'Soon') { [pscustomobject]@{ R = $r; S = $st } }
    }
    $due = @($due | Sort-Object @{ Expression = { $_.S.Days } })
    if (-not $due.Count) { Write-AppLog 'Sign-in check: nothing due.'; return $false }
    $x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="520" SizeToContent="Height" ResizeMode="NoResize" WindowStartupLocation="CenterScreen" Topmost="True"
        FontFamily="Segoe UI" FontSize="14" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <StackPanel Margin="22,18,22,16">
    <StackPanel Orientation="Horizontal">
      <Image x:Name="ChkLogo" Width="40" Height="40" Margin="0,0,14,0" RenderOptions.BitmapScalingMode="HighQuality"/>
      <TextBlock x:Name="ChkHead" FontSize="18" FontWeight="SemiBold" VerticalAlignment="Center" TextWrapping="Wrap"/>
    </StackPanel>
    <StackPanel x:Name="ChkList" Margin="0,14,0,0"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,16,0,0">
      <Button x:Name="ChkOpen" Content="Open Car Reminders" Style="{StaticResource Accent}" IsDefault="True"/>
      <Button x:Name="ChkClose" Content="Close" MinWidth="84" Margin="0" IsCancel="True"/>
    </StackPanel>
  </StackPanel>
</Window>
'@
    $w = New-XamlWindow $x
    $w.Title = $script:AppName
    $w.FindName('ChkLogo').Source = Get-AssetImage 'Car-Reminders.png'
    $over = @($due | Where-Object { $_.S.State -eq 'Overdue' }).Count
    $w.FindName('ChkHead').Text = if ($due.Count -eq 1) { '1 car date needs you' } else { "$($due.Count) car dates need you" }
    $list = $w.FindName('ChkList')
    foreach ($d in ($due | Select-Object -First 8)) {
        $lk = Get-StateLook $d.S.State
        $row = New-Object Windows.Controls.DockPanel
        $row.Margin = '0,0,0,8'
        $strip = New-Object Windows.Controls.Border
        $strip.Width = 4; $strip.CornerRadius = 2; $strip.Background = $lk.Strip; $strip.Margin = '0,0,12,0'
        [Windows.Controls.DockPanel]::SetDock($strip, 'Left')
        $tb = New-Object Windows.Controls.TextBlock
        $tb.TextWrapping = 'Wrap'
        $r1 = New-Object Windows.Documents.Run $d.R.title; $r1.FontWeight = 'SemiBold'
        $r2 = New-Object Windows.Documents.Run ($script:Dot + (Get-CarLabel (Get-Car $d.R.carId)))
        $when = if ($d.S.Days -lt 0) { "$(-$d.S.Days) day$(if (-$d.S.Days -ne 1) { 's' }) overdue" } else { Format-When $d.S.Days }
        $r3 = New-Object Windows.Documents.Run ("`n" + (Format-Day $d.S.Due) + $script:Dot + $when); $r3.Foreground = $lk.Ink
        $tb.Inlines.Add($r1); $tb.Inlines.Add($r2); $tb.Inlines.Add($r3)
        [void]$row.Children.Add($strip); [void]$row.Children.Add($tb)
        [void]$list.Children.Add($row)
    }
    if ($due.Count -gt 8) {
        $more = New-Object Windows.Controls.TextBlock
        $more.Text = "and $($due.Count - 8) more"; $more.Foreground = Get-Brush 'Soft'
        [void]$list.Children.Add($more)
    }
    $script:CheckOpen = $false
    $w.FindName('ChkOpen').Add_Click({ $script:CheckOpen = $true; [Windows.Window]::GetWindow($this).Close() })
    $w.FindName('ChkClose').Add_Click({ [Windows.Window]::GetWindow($this).Close() })
    Write-AppLog "Sign-in check: $($due.Count) due ($over overdue)."
    if ($env:CR_TEST_HOOK) { $w.Add_ContentRendered({ . $env:CR_TEST_HOOK }) }
    [void]$w.ShowDialog()
    return $script:CheckOpen
}
#endregion SIGN-IN-WINDOW

# ---------------------------------------------------------------------------
#  Start
# ---------------------------------------------------------------------------
$script:StartLook = $script:Settings.Look
$script:SelectedCar = ''
$script:Tab = 'Coming'
try {
    $startWarning = Import-CarData
    if ($Check) {
        if (-not (Show-CheckWindow)) { return }
    }
    # The sign-in shortcut follows the copy of the app that's started (a new version's folder).
    if ($script:Settings.SignInCheck -eq 'True') { try { Set-SignInCheck $true } catch { Write-AppLog "Couldn't refresh the sign-in check: $($_.Exception.Message)" } }

    $window = New-XamlWindow $mainXaml
    $script:Window = $window
    $window.Title = "$script:AppName v$script:AppVersion"   # name and version, so the title bar always shows which build is running
    $area = [Windows.SystemParameters]::WorkArea
    $script:StartWidth = 1440; $script:StartHeight = 960
    $window.Width  = [Math]::Min($area.Width, $script:StartWidth)
    $window.Height = [Math]::Min($area.Height, $script:StartHeight)
    $saved = @("$($script:Settings.Window)" -split ',' | Where-Object { $_ -ne '' })
    if ($saved.Count -ge 4) {
        $l = [double]$saved[0]; $tp = [double]$saved[1]; $wd = [double]$saved[2]; $ht = [double]$saved[3]
        $vs = [Windows.SystemParameters]::VirtualScreenWidth; $vh = [Windows.SystemParameters]::VirtualScreenHeight
        $vl = [Windows.SystemParameters]::VirtualScreenLeft; $vt = [Windows.SystemParameters]::VirtualScreenTop
        if ($wd -ge 800 -and $ht -ge 500 -and $l -ge $vl - 50 -and $tp -ge $vt - 50 -and $l + 200 -le $vl + $vs -and $tp + 100 -le $vt + $vh) {
            $window.WindowStartupLocation = 'Manual'; $window.Left = $l; $window.Top = $tp; $window.Width = $wd; $window.Height = $ht
            if ($saved.Count -ge 5 -and $saved[4] -eq '1') { $window.WindowState = 'Maximized' }
        }
    }
    if ($script:AppIcon) { $window.Icon = $script:AppIcon }
    $ui = @{}
    foreach ($n in 'ImgLogo', 'TxtSummary', 'BtnCalendar', 'BtnAddRem', 'BtnAddCar', 'BtnSettings', 'BtnHelp', 'BtnAbout', 'TxtStatus',
                   'LstCars', 'BtnEditCar', 'BtnRemoveCar', 'TabComing', 'TabAll', 'TabDone', 'TabComingText', 'TabAllText', 'TabDoneText',
                   'TxtFind', 'TxtFindHint', 'BtnClearFind', 'TxtShowing', 'BtnDone', 'BtnEdit', 'BtnRemove', 'BtnLink', 'LstRows',
                   'MnuDone', 'MnuEdit', 'MnuLink', 'MnuRemove', 'PnlEmpty', 'TxtEmpty', 'TxtEmptySub') { $ui[$n] = $window.FindName($n) }
    $script:UI = $ui
    $ui.ImgLogo.Source = Get-AssetImage 'Car-Reminders.png'

    # Cars on the left.
    $ui.LstCars.Add_SelectionChanged({
            if ($script:CarsLoading -or -not $ui.LstCars.SelectedItem) { return }
            $script:SelectedCar = $ui.LstCars.SelectedItem.Id
            $ui.BtnEditCar.IsEnabled = [bool]$script:SelectedCar
            $ui.BtnRemoveCar.IsEnabled = [bool]$script:SelectedCar
            Invoke-Safely { Update-Rows }
        })
    $ui.LstCars.Add_MouseDoubleClick({ if ($script:SelectedCar) { Invoke-Safely { if (Show-CarForm (Get-Car $script:SelectedCar)) { Update-View; Set-Status 'Car saved.' 'Good' } } } })
    $ui.BtnAddCar.Add_Click({ Invoke-Safely { if (Show-CarForm $null) { Update-View; Set-Status "$((Get-Car $script:SelectedCar).name) added." 'Good' } } })
    $ui.BtnEditCar.Add_Click({ Invoke-Safely { if (Show-CarForm (Get-Car $script:SelectedCar)) { Update-View; Set-Status 'Car saved.' 'Good' } } })
    $ui.BtnRemoveCar.Add_Click({ Invoke-Safely { Invoke-RemoveCar } })
    $ui.BtnAddRem.Add_Click({ Invoke-Safely { if (Show-ReminderForm $null $script:SelectedCar) { Update-View; Set-Status 'Reminder added.' 'Good' } } })
    $ui.BtnCalendar.Add_Click({ Invoke-Safely { Save-Calendar } })

    # Tabs and Find.
    foreach ($t in @(@('TabComing', 'Coming'), @('TabAll', 'All'), @('TabDone', 'Done'))) {
        $ui[$t[0]].Tag = $t[1]
        $ui[$t[0]].Add_Checked({ $script:Tab = $this.Tag; if ($script:UI) { Invoke-Safely { Update-Rows } } })
    }
    $ui.TxtFind.Add_TextChanged({
            $ui.BtnClearFind.IsEnabled = [bool]$ui.TxtFind.Text
            $ui.TxtFindHint.Visibility = if ($ui.TxtFind.Text) { 'Collapsed' } else { 'Visible' }
            Invoke-Safely { Update-Rows }
        })
    $ui.BtnClearFind.Add_Click({ $ui.TxtFind.Clear(); [void]$ui.TxtFind.Focus() })
    $ui.TxtFind.Add_PreviewKeyDown({ param($s, $e) if ($e.Key -eq 'Escape' -and $ui.TxtFind.Text) { $e.Handled = $true; $ui.TxtFind.Clear() } })

    # The list and its buttons.
    $ui.LstRows.Add_SelectionChanged({ Update-Actions })
    $ui.LstRows.Add_MouseDoubleClick({
            param($s, $e)
            $o = $e.OriginalSource
            while ($o -and -not ($o -is [Windows.Controls.ListBoxItem])) { $o = [Windows.Media.VisualTreeHelper]::GetParent($o) }
            if ($o -and -not $o.DataContext.IsHistory) { Invoke-Safely { Invoke-Edit } }
        })
    $ui.LstRows.Add_PreviewKeyDown({
            param($s, $e)
            if ($e.Key -eq 'Enter') { $e.Handled = $true; Invoke-Safely { Invoke-Edit } }
            elseif ($e.Key -eq 'Delete') { $e.Handled = $true; Invoke-Safely { Invoke-Remove } }
            elseif ($e.Key -eq 'D') { $e.Handled = $true; Invoke-Safely { Invoke-Done } }
        })
    $ui.BtnDone.Add_Click({ Invoke-Safely { Invoke-Done } }); $ui.MnuDone.Add_Click({ Invoke-Safely { Invoke-Done } })
    $ui.BtnEdit.Add_Click({ Invoke-Safely { Invoke-Edit } }); $ui.MnuEdit.Add_Click({ Invoke-Safely { Invoke-Edit } })
    $ui.BtnRemove.Add_Click({ Invoke-Safely { Invoke-Remove } }); $ui.MnuRemove.Add_Click({ Invoke-Safely { Invoke-Remove } })
    $ui.BtnLink.Add_Click({ Invoke-Safely { Invoke-Link } }); $ui.MnuLink.Add_Click({ Invoke-Safely { Invoke-Link } })

    $ui.BtnSettings.Add_Click({ Invoke-Safely { Show-Settings } })
    $ui.BtnHelp.Add_Click({ Show-Help })
    $ui.BtnAbout.Add_Click({ Show-About -Owner $window })
    $window.Add_PreviewKeyDown({
            param($s, $e)
            $ctrl = [Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Control
            if ($e.Key -eq 'F1') { $e.Handled = $true; Show-Help }
            elseif ($ctrl -and $e.Key -eq 'F') { $e.Handled = $true; [void]$ui.TxtFind.Focus(); $ui.TxtFind.SelectAll() }
        })

    $window.Add_ContentRendered({
            Invoke-Safely {
                Update-View
                if ($startWarning) { Set-Status $startWarning 'Bad' }
                elseif (-not @($script:Data.cars).Count) { Set-Status 'Welcome. Click + Add car to start.' }
                if ($env:CR_TEST_HOOK) { . $env:CR_TEST_HOOK }
            }
        })
    $window.Add_Closing({
            $b = $window.RestoreBounds
            if ($b.Width -gt 0 -and $b.Height -gt 0) {
                $script:Settings.Window = '{0},{1},{2},{3},{4}' -f [int]$b.Left, [int]$b.Top, [int]$b.Width, [int]$b.Height, $(if ($window.WindowState -eq 'Maximized') { 1 } else { 0 })
            }
            Save-AppSetting
        })
    Write-AppLog "Started v$script:AppVersion from $script:ProgramDir$(if ($Check) { ' (from the sign-in check)' })"
    [void]$window.ShowDialog()
} catch {
    $inner = $_.Exception.InnerException
    $where = if ($inner -and $inner.ErrorRecord) { $inner.ErrorRecord.InvocationInfo.PositionMessage + ' ' + $inner.ErrorRecord.ScriptStackTrace } else { $_.InvocationInfo.PositionMessage }
    Write-AppLog "Error: $($_.Exception.Message) $where"
    [void](Show-AppMessage "$script:AppName couldn't start:`n`n$($_.Exception.Message)`n`nDetails are in $script:LogPath" -Owner $null)
    exit 1
}
