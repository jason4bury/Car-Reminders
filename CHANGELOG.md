# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), with versions numbered
`<major>.<minor>` and a two-digit minor (v1.00, v1.01 ... v1.10) to match the release folder names.

## [Unreleased]

## [1.04] - 2026-12-27

### Changed
- **Help** has a new look, like Download Queue Board's: buttons along the top for each topic (Getting started, Your dates, Reminders and More), a big title for the page, headings in the app's colour, and lists with bullets and numbers so the steps are easier to follow. The wording is the same, just grouped into pages.

## [1.03] - 2026-12-26
### Changed
- Easier-to-see scrollbars in the light look: the scrollbar handle is now a darker shade, so it stands out from the window behind it. The dark look is unchanged.

## [1.02] - 2026-12-26
### Changed
- When something goes wrong quietly behind the scenes (for example a backup whose list can't be read), it's now written to the log, so it's easier to find out why. Nothing else changes in how the app works.

## [1.01] - 2026-12-25
### Changed
- **Help** now names every button: Add car, Remove car and Open Car Reminders in the sign-in check window.

## [1.00] - 2026-12-08
First release.

### Added
- Cars: a name you know it by, the make and model, the registration (kept on this PC only) and notes. Add car takes the MOT, road tax, insurance and service dates you know, and makes a reminder for each. Edit car has the same date boxes (and breakdown cover), showing the car's dates, to add or change them later.
- Reminders for MOT, road tax, insurance, service, breakdown cover or anything else, each with its due date, how often it comes round (once, monthly to every 10 years), how many days before to warn, the company, cost and notes.
- Coming up, All and Done tabs, with counts. Overdue is red, due soon is amber and the rest are green, with the date and how far away it is (*in 12 days*, *3 days overdue*). The cars list shows how many of each car's dates are overdue or due soon, and the summary adds them all up.
- Done: the day it was done, cost, company, mileage and notes go into the car's history, and the next date is worked out. An MOT done up to a month (less a day) early keeps its date; otherwise it's a year (less a day) from the test. A service counts from the day it was done; the rest from the date they were due. Empty Next due for something that won't come round again.
- Check MOT on GOV.UK and Tax it on GOV.UK open the official pages, with the registration copied ready to paste. Nothing is looked up or sent by the app.
- Save to calendar: every date as an .ics file, with an alarm at its warning time and on the day, for Outlook, Windows Calendar or a phone.
- The sign-in check (Settings, off to start with): a Car Reminders check shortcut in the Startup folder shows a small window at sign-in only when something is overdue or due soon, with Open Car Reminders.
- Dates typed the way you'd write them (12/3/2027, 12 Mar 2027, 25/12), with the day shown underneath, a Today button and a Clear button by every box.
- Backup and Restore (one zip; Restore keeps the current list as a copy first). cars.json is written safely, with the last one kept as cars.json.bak.
- Find (Ctrl+F, with Clear), keys (Enter edit, D done, Delete remove), a right-click menu, Light, Dark or the same as Windows, slim scroll bars, Help (F1) and About. Remembers the window's size and place.
- tools\New-DemoData.ps1 makes a made-up list for trying it out, and tools\Test-CarReminders.ps1 checks the date sums and the screens.
