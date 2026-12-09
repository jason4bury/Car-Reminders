<#
.SYNOPSIS
    In-app checks and screenshots for Car Reminders. Not run on its own: Car-Reminders.ps1 dot-sources
    it once its window is up, when CR_TEST_HOOK points at this file.

.DESCRIPTION
    Use it with made-up data (tools\New-DemoData.ps1) in a folder of its own:
        $env:CR_DATA_DIR  = the demo folder      (never your real one)
        $env:CR_TODAY     = yyyy-MM-dd           (the day the demo was made for)
        $env:CR_TEST_HOOK = this file
        $env:CR_SHOT_DIR  = where the screenshots and results.txt go
        $env:CR_SHOT_SET  = Full (checks and every screenshot) or Look (one screenshot, such as for dark)
    It checks the date sums, the list, a Done, Remove and the calendar file, saves screenshots and
    closes the app. Results are in results.txt (PASS / FAIL lines).

.NOTES
    Copyright (c) 2026 Jason Rhodes - MIT licence (see LICENSE)
#>

$TestOut = $env:CR_SHOT_DIR
if (-not $TestOut) { return }
if (-not (Test-Path -LiteralPath $TestOut)) { New-Item -ItemType Directory -Path $TestOut -Force | Out-Null }
$TestSet = if ($env:CR_SHOT_SET) { $env:CR_SHOT_SET } else { 'Full' }
$script:TestResults = New-Object Collections.ArrayList
function Test-That([string]$Name, [bool]$Ok, $Got) {
    [void]$script:TestResults.Add(('{0}  {1}{2}' -f $(if ($Ok) { 'PASS' } else { 'FAIL' }), $Name, $(if (-not $Ok) { "   (got: $Got)" } else { '' })))
}
function Wait-Ui {
    for ($i = 0; $i -lt 3; $i++) {
        [Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([action] {}, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
        Start-Sleep -Milliseconds 150
    }
}
function Save-Shot([Windows.Window]$W, [string]$Name) {
    <# The window as it is on screen, title bar and all. #>
    Wait-Ui
    $W.Activate() | Out-Null
    Wait-Ui
    # The visible frame only (Windows 11 counts invisible resize borders as part of the window).
    if (-not ('CrShotDwm' -as [type])) {
        Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class CrShotDwm { [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int a, int[] r, int s); }'
    }
    $hwnd = (New-Object Windows.Interop.WindowInteropHelper $W).Handle
    $r = New-Object int[] 4
    [void][CrShotDwm]::DwmGetWindowAttribute($hwnd, 9, $r, 16)   # 9 = extended frame bounds, in screen pixels
    $x = $r[0]; $y = $r[1]; $wd = $r[2] - $r[0]; $ht = $r[3] - $r[1]
    Add-Type -AssemblyName System.Drawing
    $bmp = New-Object Drawing.Bitmap $wd, $ht
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($x, $y, 0, 0, $bmp.Size)
    $g.Dispose()
    $bmp.Save((Join-Path $TestOut "$Name.png"), [Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
}
function Get-Iso($d) { if ($null -eq $d) { return '' } return $d.ToString('yyyy-MM-dd') }

# --- The sign-in check window ---------------------------------------------------
if (-not $script:UI) {
    $cw = $this
    Save-Shot $cw 'sign-in-check'
    Test-That 'Sign-in check window shows' $true ''
    $script:TestResults | Set-Content -LiteralPath (Join-Path $TestOut 'results-check.txt') -Encoding UTF8
    $cw.Close()
    return
}

$w = $script:Window
$w.Topmost = $true
if ($TestSet -eq 'Look') {
    Save-Shot $w 'main-window-dark'
    $w.Topmost = $false
    $w.Close()
    return
}

# --- Date sums -------------------------------------------------------------------
$t = { param($text, $want) $got = Get-Iso (ConvertTo-Day $text); Test-That "Date '$text' = '$want'" ($got -eq $want) $got }
& $t '12/3/2027' '2027-03-12'
& $t '12 Mar 2027' '2027-03-12'
& $t '12 March 2027' '2027-03-12'
& $t '12th March 2027' '2027-03-12'
& $t '2027-03-12' '2027-03-12'
& $t '12-03-27' '2027-03-12'
& $t '31/2/2027' ''
& $t 'next week' ''
& $t '' ''
$today = Get-Today
$xmas = New-Object DateTime $today.Year, 12, 25; if ($xmas -lt $today) { $xmas = $xmas.AddYears(1) }
& $t '25/12' (Get-Iso $xmas)
$newYear = New-Object DateTime ($today.Year + 1), 1, 1
& $t '1 Jan' (Get-Iso $newYear)

$nd = { param($kind, $due, $repeat, $done, $want)
    $r = [pscustomobject]@{ kind = $kind; due = $due; repeat = $repeat }
    $got = Get-Iso (Get-NextDue $r ([datetime]::ParseExact($done, 'yyyy-MM-dd', $null)))
    Test-That "Next $kind due $due done $done = '$want'" ($got -eq $want) $got }
& $nd 'MOT' '2027-03-12' 12 '2027-03-01' '2028-03-12'   # within the month: keeps its date
& $nd 'MOT' '2027-03-12' 12 '2027-02-13' '2028-03-12'   # a month less a day: still keeps it
& $nd 'MOT' '2027-03-12' 12 '2027-02-12' '2028-02-11'   # earlier: a year less a day from the test
& $nd 'MOT' '2027-03-12' 12 '2027-03-20' '2028-03-19'   # late
& $nd 'MOT' '' 12 '2027-03-20' '2028-03-19'
& $nd 'Road tax' '2026-12-01' 12 '2026-12-08' '2027-12-01'
& $nd 'Road tax' '2026-10-05' 1 '2026-12-08' '2027-01-05'
& $nd 'Insurance' '2026-12-20' 12 '2026-12-08' '2027-12-20'
& $nd 'Service' '2026-11-01' 12 '2026-12-08' '2027-12-08'
& $nd 'Other' '2026-12-01' 0 '2026-12-08' ''

foreach ($c in @(@(0, 'today'), @(1, 'tomorrow'), @(-1, 'yesterday'), @(45, 'in 45 days'), @(100, 'in about 3 months'), @(800, 'in about 2 years'), @(-10, '10 days ago'))) {
    $got = Format-When $c[0]; Test-That "When $($c[0]) = '$($c[1])'" ($got -eq $c[1]) $got
}
foreach ($c in @(@('54.85', ([string][char]0x00A3 + '54.85')), @('1200', ([string][char]0x00A3 + '1,200')), @(([string][char]0x00A3 + '89'), ([string][char]0x00A3 + '89')), @('abc', ''))) {
    $got = Format-Money $c[0]; Test-That "Money '$($c[0])' = '$($c[1])'" ($got -eq $c[1]) $got
}

# --- The list ----------------------------------------------------------------------
$ui = $script:UI
Wait-Ui
$rows = @($ui.LstRows.ItemsSource)
Test-That 'Coming up has 4 rows (1 overdue, 3 due soon)' ($rows.Count -eq 4) $rows.Count
Test-That 'Overdue is first' ($rows.Count -and $rows[0].Chip -eq 'Overdue') $(if ($rows.Count) { $rows[0].Chip })
Test-That 'Summary says 1 overdue, 3 due soon' ($ui.TxtSummary.Text -like '*1 overdue*3 due soon*') $ui.TxtSummary.Text
Save-Shot $w 'main-window'

$ui.TabAll.IsChecked = $true; Wait-Ui
Test-That 'All has 13 rows' (@($ui.LstRows.ItemsSource).Count -eq 13) @($ui.LstRows.ItemsSource).Count
$ui.LstCars.SelectedIndex = 1; Wait-Ui   # Blue hatchback (sorted by name)
Test-That 'Blue hatchback has 5 dates' (@($ui.LstRows.ItemsSource).Count -eq 5) @($ui.LstRows.ItemsSource).Count
$ui.LstRows.SelectedIndex = 0; Wait-Ui
Test-That 'Insurance picked: no GOV.UK button' ($ui.BtnLink.Visibility -eq 'Collapsed') $ui.BtnLink.Visibility
$ui.LstRows.SelectedIndex = 1; Wait-Ui
Test-That 'MOT picked: Check MOT button' ($ui.BtnLink.Visibility -eq 'Visible' -and $ui.BtnLink.Content -eq 'Check MOT on GOV.UK') $ui.BtnLink.Content
Save-Shot $w 'one-car'

$ui.TxtFind.Text = 'garage'; Wait-Ui
Test-That 'Find garage: 2 rows for the car' (@($ui.LstRows.ItemsSource).Count -eq 2) @($ui.LstRows.ItemsSource).Count
Test-That 'Find Clear is on' $ui.BtnClearFind.IsEnabled $ui.BtnClearFind.IsEnabled
$ui.TxtFind.Clear(); Wait-Ui

# --- Done (fills the form and saves it) ---------------------------------------------
$mot = @($ui.LstRows.ItemsSource) | Where-Object { $_.Title -eq 'MOT' } | Select-Object -First 1
$ui.LstRows.SelectedItem = $mot; Wait-Ui
$oldDue = ConvertFrom-IsoDay $mot.Rem.due
$histBefore = @($script:Data.history).Count
$script:FormShot = {
    param($fw)
    Save-Shot $fw 'done'
    $fw.FindName('F_mileage').Text = '49,120'
    $fw.FindName('FormSave').RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Button]::ClickEvent)))
}
Invoke-Done
$script:FormShot = $null
$remNow = $script:Data.reminders | Where-Object { $_.id -eq $mot.Id }
Test-That 'Done: MOT done early keeps its date, a year on' ($remNow.due -eq (Get-Iso $oldDue.AddYears(1))) $remNow.due
Test-That 'Done: history has one more' (@($script:Data.history).Count -eq $histBefore + 1) @($script:Data.history).Count
Test-That 'Done: mileage kept' (($script:Data.history | Select-Object -Last 1).mileage -eq '49120') ($script:Data.history | Select-Object -Last 1).mileage

$ui.TabDone.IsChecked = $true; Wait-Ui
Test-That 'Done tab for the car: 4 rows' (@($ui.LstRows.ItemsSource).Count -eq 4) @($ui.LstRows.ItemsSource).Count
Save-Shot $w 'history'

# --- The Add car form (a screenshot, then Cancel) ------------------------------------
$script:FormShot = { param($fw) $fw.FindName('F_name').Text = 'Red estate'; $fw.FindName('F_MOT').Text = '14/5/2027'; Save-Shot $fw 'add-car'; $fw.Close() }
[void](Show-CarForm $null)
$script:FormShot = $null
Test-That 'Add car cancelled: still 3 cars' (@($script:Data.cars).Count -eq 3) @($script:Data.cars).Count

# --- Edit car: add a date it hasn't got (Sam's car has no service) -----------------------
$sam = $script:Data.cars | Where-Object { $_.name -eq 'Sam''s car' }
$before = @($script:Data.reminders | Where-Object { $_.carId -eq $sam.id }).Count
$script:FormShot = { param($fw) $fw.FindName('F_Service').Text = '1/6/2027'; Save-Shot $fw 'edit-car'; $fw.FindName('FormSave').RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Button]::ClickEvent))) }
[void](Show-CarForm $sam)
$script:FormShot = $null
$svc = $script:Data.reminders | Where-Object { $_.carId -eq $sam.id -and $_.kind -eq 'Service' }
Test-That 'Edit car: service date added' ((@($script:Data.reminders | Where-Object { $_.carId -eq $sam.id }).Count -eq $before + 1) -and $svc.due -eq '2027-06-01') $svc.due
$script:FormShot = { param($fw) $fw.FindName('F_MOT').Text = '2/2/2028'; $fw.FindName('FormSave').RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Button]::ClickEvent))) }
[void](Show-CarForm $sam)
$script:FormShot = $null
$motSam = @($script:Data.reminders | Where-Object { $_.carId -eq $sam.id -and $_.kind -eq 'MOT' })
Test-That 'Edit car: MOT date changed, not doubled' ($motSam.Count -eq 1 -and $motSam[0].due -eq '2028-02-02') ($motSam | ForEach-Object { $_.due })

# --- Calendar file ---------------------------------------------------------------------
$ics = Join-Path $TestOut 'Car Reminders.ics'
$n = Write-CalendarFile $ics
$text = Get-Content -LiteralPath $ics -Raw
Test-That 'Calendar: 14 events' ($n -eq 14 -and ([regex]::Matches($text, 'BEGIN:VEVENT')).Count -eq 14) $n
Test-That 'Calendar: alarms' ($text -match 'TRIGGER:-P30D') ''

# --- Back to the start, for the README -------------------------------------------------
$ui.LstCars.SelectedIndex = 0; $ui.TabComing.IsChecked = $true; Wait-Ui

$script:TestResults | Set-Content -LiteralPath (Join-Path $TestOut 'results.txt') -Encoding UTF8
$w.Topmost = $false
$w.Close()
