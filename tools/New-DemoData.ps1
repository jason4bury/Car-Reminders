<#
.SYNOPSIS
    Writes a made-up cars.json (three cars, their dates and some history) for trying Car Reminders
    out and for the README screenshots.

.DESCRIPTION
    The dates are worked out from -Today, so the list always has something overdue, something due
    soon and the rest OK. No registrations: the screenshots show nothing real.

.EXAMPLE
    .\tools\New-DemoData.ps1 -OutDir "$env:TEMP\Car Reminders demo"
    $env:CR_DATA_DIR = "$env:TEMP\Car Reminders demo"; .\src\Car-Reminders.ps1

.NOTES
    Copyright (c) 2026 Jason Rhodes - MIT licence (see LICENSE)
#>

#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OutDir,
    [datetime]$Today = [datetime]::Today,
    [ValidateSet('Light', 'Dark', 'System')][string]$Look = 'Light'
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
function D([int]$Days) { return $Today.AddDays($Days).ToString('yyyy-MM-dd') }

$cars = @(
    [ordered]@{ id = 'car1'; name = 'Blue hatchback'; model = 'Ford Fiesta 1.0 Zetec'; reg = ''; notes = 'Tyres 195/55 R16. Locking wheel nut in the glovebox.'; added = (D -400) }
    [ordered]@{ id = 'car2'; name = 'The camper'; model = 'VW Transporter T6'; reg = ''; notes = ''; added = (D -400) }
    [ordered]@{ id = 'car3'; name = 'Sam''s car'; model = 'Toyota Yaris Hybrid'; reg = ''; notes = ''; added = (D -200) }
)
$n = 0
function New-Rem($Car, $Kind, $Title, $Due, $Repeat, $Warn, $Company, $Cost, $Notes) {
    $script:n++
    return [ordered]@{ id = "rem$script:n"; carId = $Car; kind = $Kind; title = $Title; due = $Due; repeat = $Repeat; warnDays = $Warn; company = $Company; cost = $Cost; notes = $Notes }
}
$reminders = @(
    (New-Rem 'car1' 'MOT' 'MOT' (D 12) 12 30 'Station Road Garage' '54.85' '')
    (New-Rem 'car1' 'Road tax' 'Road tax' (D 54) 12 30 '' '195' 'Paid yearly')
    (New-Rem 'car1' 'Insurance' 'Insurance' (D -3) 12 30 'Example Insurance' '412' 'Get three quotes first')
    (New-Rem 'car1' 'Service' 'Service' (D 128) 12 30 'Station Road Garage' '189' '')
    (New-Rem 'car1' 'Breakdown cover' 'Breakdown cover' (D 211) 12 30 'Example Rescue' '89' '')
    (New-Rem 'car2' 'MOT' 'MOT' (D 163) 12 30 'Station Road Garage' '54.85' '')
    (New-Rem 'car2' 'Road tax' 'Road tax' (D 21) 12 30 '' '345' '')
    (New-Rem 'car2' 'Insurance' 'Insurance' (D 250) 12 30 'Example Insurance' '536' '')
    (New-Rem 'car2' 'Other' 'Habitation check' (D 75) 12 30 'Camper Care' '120' 'Damp test and gas check')
    (New-Rem 'car3' 'MOT' 'MOT' (D 301) 12 30 '' '' '')
    (New-Rem 'car3' 'Insurance' 'Insurance' (D 5) 12 30 'Example Direct' '688' '')
    (New-Rem 'car3' 'Road tax' 'Road tax' (D 330) 12 30 '' '' '')
    (New-Rem 'car3' 'Other' 'Cambelt change' (D 640) 0 60 '' '' 'At 60,000 miles or 6 years, whichever first')
)
$history = @(
    [ordered]@{ id = 'h1'; carId = 'car1'; kind = 'MOT'; title = 'MOT'; due = (D -353); doneOn = (D -360); cost = '54.85'; company = 'Station Road Garage'; mileage = '41250'; notes = 'Passed. Advisory: front tyres wearing.' }
    [ordered]@{ id = 'h2'; carId = 'car1'; kind = 'Service'; title = 'Service'; due = (D -230); doneOn = (D -237); cost = '189'; company = 'Station Road Garage'; mileage = '44980'; notes = 'Full service' }
    [ordered]@{ id = 'h3'; carId = 'car2'; kind = 'Insurance'; title = 'Insurance'; due = (D -115); doneOn = (D -120); cost = '536'; company = 'Example Insurance'; mileage = ''; notes = 'Switched, saved 64' }
    [ordered]@{ id = 'h4'; carId = 'car1'; kind = 'Other'; title = 'Two front tyres'; due = ''; doneOn = (D -40); cost = '168'; company = 'Tyre Place'; mileage = '48210'; notes = '' }
)
$data = [ordered]@{ format = 1; cars = $cars; reminders = $reminders; history = $history }
[IO.File]::WriteAllText((Join-Path $OutDir 'cars.json'), (ConvertTo-Json -InputObject $data -Depth 6), (New-Object Text.UTF8Encoding $false))
[IO.File]::WriteAllText((Join-Path $OutDir 'settings.json'), (ConvertTo-Json -InputObject ([ordered]@{ Look = $Look; SignInCheck = 'False'; Window = '' })), (New-Object Text.UTF8Encoding $false))
Write-Output "Made-up cars.json and settings.json ($Look) in $OutDir"
