<p align="center">
  <img src="assets/Car-Reminders.png" alt="Car Reminders icon" width="128">
</p>

# Car Reminders

Never miss an MOT, road tax, insurance renewal or service again.

![Version](https://img.shields.io/badge/version-v1.03-blue) ![Platform](https://img.shields.io/badge/platform-Windows-0078D6) ![PowerShell](https://img.shields.io/badge/PowerShell-5.1-5391FE) ![Licence](https://img.shields.io/badge/licence-MIT-green) ![Last commit](https://img.shields.io/github/last-commit/jason4bury/Car-Reminders)

## ✨ Features

Car Reminders is a PowerShell/WPF tool for keeping track of MOT, road tax, insurance and other car dates. Add your cars and the dates that matter, and it shows what's overdue and what's coming up, so nothing slips by. It works without the internet and keeps everything on your PC.

- **Every car in one place**: a name you know it by, the make and model, and the registration if you like. Type the MOT, road tax, insurance and service dates you know when you add a car, and each becomes a reminder. **Edit car** shows the same boxes, so you can add or change them any time.
- **Any date you need**: MOT, road tax, insurance, service, breakdown cover or anything else (a habitation check, a cambelt change), each with how often it comes round, how early to warn you, the company, the cost and notes.
- **Coming up at a glance**: overdue in red, due soon in amber, the rest in green, with the date and how far away it is (*in 12 days*, *3 days overdue*). Each car shows how many of its dates need you.
- **Done, and on to the next one**: mark it done with the date, cost and mileage, and the next date is worked out for you. The MOT follows the rules: done up to a month (less a day) early, it keeps its date. Everything done is kept on the Done tab as the car's history.
- **GOV.UK in one click**: *Check MOT on GOV.UK* and *Tax it on GOV.UK* open the official pages with the registration copied, ready to paste.
- **On your calendar**: *Save to calendar* saves every date as an `.ics` file, with an alarm at its warning time, for Outlook, Windows Calendar or your phone.
- **A nudge when you sign in** (if you want it): a small window shows anything overdue or due soon when you sign in to Windows, and nothing at all when nothing's due.
- **Dates typed the way you write them**: 12/3/2027, 12 Mar 2027 or just 25/12, with the day shown underneath so you can see it's right.
- **Find**, Backup and Restore, **light, dark or the same as Windows**, a Clear button by every box, slim scroll bars, Help (F1) and About.

## 🖼️ Screenshots

![Car Reminders showing what's coming up for three made-up cars](docs/screenshots/main-window.png)

![Car Reminders in the dark look](docs/screenshots/main-window-dark.png)

![Marking an MOT as done](docs/screenshots/done.png)

![A car's history on the Done tab](docs/screenshots/history.png)

![The sign-in check](docs/screenshots/sign-in-check.png)

The cars and companies in the screenshots are made up.

## 📋 Requirements

- Windows 10 or 11.
- Windows PowerShell 5.1 (built into Windows) with .NET Framework 4.7.2 or later.
- No internet connection is needed (only to open the GOV.UK pages).

## 📦 Installation

1. Download `Car-Reminders-v1.03.zip` from the [latest release](../../releases/latest) and unzip it wherever you like to keep it.
2. Double-click **Car Reminders.cmd** in the unzipped folder. It makes a **Car Reminders** shortcut there and in the Start menu, and starts the tool. From then on, use the shortcut, the Start menu or a pinned taskbar button.

Nothing is installed and no Windows settings are changed. The shortcut runs the script with PowerShell's execution policy bypassed for that run only.

**From the repo:** clone it and double-click **Start Car Reminders.cmd**.

### Why no exe

Home tools used to ship as PS2EXE exes, and antivirus programs (ESET among them) kept flagging those exes as generic trojans by mistake. A plain script and a shortcut give the same one-click start without the false alarms, and you can read exactly what runs.

### Build a release

Double-click **Build.cmd** in the repo folder. It reads `build.json`, checks every script for syntax errors and that `$script:AppVersion` matches the newest `CHANGELOG.md` entry, runs PSScriptAnalyzer if it's installed, copies the release files into `..\Builds\Car Reminders v<version>\`, zips that folder for the GitHub release, refreshes `..\Builds\Car Reminders.lnk` (what the Home Launcher starts) and scans the result with ESET's command-line scanner if it's installed.

`tools\` holds scripts that aren't part of the release: `Make-Icon.ps1 -Colour '#RRGGBB'` draws the icon in the app's colour, `New-DemoData.ps1 -OutDir <folder>` makes a made-up list to try it with, and `Test-CarReminders.ps1` checks the date sums and the screens (see the notes at its top).

## 🚀 Usage

1. Start Car Reminders (the shortcut, the Start menu, or **Car Reminders.cmd**).
2. Click **+ Add car**, give it a name, and type the dates you know: MOT due, road tax due, insurance renews, service due. Leave any you don't know empty.
3. **Coming up** shows what's overdue or due soon. **All** shows every date, soonest first. Click a car on the left to see only its dates.
4. Click **Add reminder** for anything else, such as breakdown cover or a cambelt change. Pick what it is and the rest is filled in for you.
5. When something's done, pick it and click **Done...**. Check the next date (it's worked out for you), add the cost and mileage if you like, and click **Mark as done**.
6. For an MOT or road tax, click **Check MOT on GOV.UK** or **Tax it on GOV.UK**, and paste the registration (Ctrl+V).
7. Click **Save to calendar...** to have the dates on your phone or in Outlook too, and tick **Check when I sign in to Windows** in Settings for a nudge at sign-in.

Keyboard: F1 Help; Ctrl+F Find (Escape empties it); in the list, Enter edits, D marks done and Delete removes.

## ⚙️ Configuration

**Where your data lives:** everything Car Reminders stores is in `%APPDATA%\Car Reminders\`. It stays on your PC and is never inside the repo or the `Builds\` folder, so rebuilding or updating can't touch it.

- `cars.json`: your cars, their dates and the history (with `cars.json.bak`, the one before the last change).
- `settings.json`: the look, the sign-in check, and where the window was.
- `Car Reminders.log`: anything that went wrong.

**Settings** has the look (Light, Dark or the same as Windows, which is the start setting), the sign-in check, and Backup and Restore.

**The sign-in check** puts a shortcut called *Car Reminders check* in your Startup folder (`shell:startup`), pointed at the copy of Car Reminders you start. After an update, start the new version once so it follows. Untick it in Settings to take it away.

Car Reminders isn't connected with GOV.UK, the DVLA or the DVSA. It only reminds you: always check the date on your MOT certificate, tax reminder or insurance documents.

## 📝 Changelog

See [CHANGELOG.md](CHANGELOG.md).

## 📄 Licence

[MIT](LICENSE). Copyright (c) 2026 Jason Rhodes.

Created by Jason Rhodes, built with Claude (Anthropic).
