<p align="center"><img src="docs/media/icon.png" width="86" alt=""></p>

<h1 align="center">StudyTimer</h1>

<p align="center"><a href="README.md">简体中文</a>　·　English</p>

<p align="center">
  <strong>A floating study timer for Mac that stays in view while you work.</strong><br>
  Count up or down, then see when you studied and how it added up. No account required. Your history stays on your Mac.
</p>

<p align="center">
  <a href="https://github.com/Harry6400/study-timer/releases/latest/download/StudyTimer-macOS-arm64.dmg"><strong>Download for Mac · DMG</strong></a>　·　
  <a href="https://github.com/Harry6400/study-timer/releases/latest/download/StudyTimer-macOS-arm64.zip">Download ZIP</a>　·　
  <a href="https://github.com/Harry6400/study-timer/releases/tag/v0.3.0">Release notes</a>　·　
  <a href="https://github.com/Harry6400/study-timer/issues">Report an issue</a>
  <br>
  <sub>v0.3.0　·　Apple Silicon (M-series) Mac　·　macOS 26 or later</sub>
</p>

<p align="center">
  <img src="docs/media/controls-en.png" width="380" alt="Choose Stopwatch, a quick timer or a custom duration">
  <img src="docs/media/pause-en.png" width="380" alt="A 25-minute timer paused with 19 minutes and 32 seconds remaining">
</p>

**First time here?** Click the left half to choose a duration and start timing. Click the right half to pause or resume. Open **Statistics** to see your day on a timeline.

**Switch languages** with **中文** or **EN** at the top right of the main window. To follow your Mac’s preferred language, go to **Settings → General → Language** (设置 → 通用 → 语言) and select **System Default**. StudyTimer uses Simplified Chinese if your primary language is Chinese and English otherwise.

<p align="center">
  <a href="#get-started">Get started</a>　·　
  <a href="#review-a-day">Review a day</a>　·　
  <a href="#edit-a-session">Edit a session</a>　·　
  <a href="#trends-and-insights">Trends and insights</a>　·　
  <a href="#faq">FAQ</a>
</p>

## Get started

1. Open the DMG, drag `StudyTimer.app` into Applications and launch it there. If you downloaded the ZIP, unzip it first.
2. Click the **left half** of the timer. Pick **Stopwatch**, **15m**, **25m** or **45m** and press Return. For a 90-minute session, choose **Custom** and enter `90` or `1:30:00`.
3. Click the **right half** to pause. Click again when you return. You can also use `⌃⇧⌘P` from another app.

> [!IMPORTANT]
> **Upgrading?** Export a full JSON backup before quitting the old version and replacing it. In v0.2.0, look for **完整备份** under **设置 → 学习数据**. In v0.3.0, use **Settings → Data → Back Up**. If short-session cleanup is enabled, launching the app permanently removes sessions under one minute from completed study days. You can turn this off in Data.

<details>
<summary><strong>macOS blocked the first launch?</strong> Check the signature and download</summary>

The app is signed locally and has not been notarized by Apple. Confirm that you downloaded it from [this project's releases](https://github.com/Harry6400/study-timer/releases) and read [Apple's guidance](https://support.apple.com/en-us/102445). If you trust the app, check the options in **System Settings → Privacy & Security**.

Save [SHA256SUMS.txt](https://github.com/Harry6400/study-timer/releases/latest/download/SHA256SUMS.txt) alongside the latest DMG or ZIP. Run the following command in that folder and look for `OK` next to the file you downloaded.

```sh
shasum -a 256 -c SHA256SUMS.txt --ignore-missing
```

</details>

### What happens when I pause?

| Mode | Pause | Resume |
| --- | --- | --- |
| Stopwatch | Saves the session and resets the display to `00:00` | Starts a new session. Today's total keeps growing. |
| Countdown | Saves time studied and keeps the remaining time | After 6 minutes of a 25-minute timer, resume at `19:00`. |

Pause time never counts toward study time. After a manual pause, a small badge briefly shows what was saved, then the reason for the pause and how long it has lasted. Reopen the app on the same study day and the pause duration is still there.

When a countdown ends, repeat it, start a new timer or take a five-minute break. Breaks do not count as study time. The next session starts when you're ready.

### Adjust the floating timer

- Hover over a button to see its outline. Click **Today** to show or hide the daily total. Use the pin to keep the timer above other windows.
- Drag the left half to move the timer or an edge to resize it. **Hide** or `Esc` closes the controls while the timer keeps running.
- Change the three quick timers (1–180 minutes each) in **Settings → Appearance & Presets**. If you set a daily goal, you can show progress in the Today badge.
- The sun or moon changes the main window's appearance independently of the floating timer. Click **Show Floating Timer** or press `⌘0` to return to the desktop controls.

[View General settings](docs/media/settings-en.png)

## Review a day

Open **Statistics → Timeline** and choose a date from the calendar. The example below shows **4h 32m** across five sessions. Click a row for the exact start and end times.

![Timeline showing the daily goal, calendar, two clock rings and five study sessions](docs/media/timeline-en.png)

The left ring covers 04:00–16:00 and the right ring continues to 04:00 the next day. Hover over **15:40–16:45** and both purple arcs light up. They belong to the same session.

## Edit a session

**Forgot to pause for 25 minutes?** Click the pencil beside the session. In this example, drag the end marker from 16:45 back to 16:20. Check that the duration changes from 65 to 40 minutes, then click **Save**. Typing a duration also updates the end time.

![Editing a session that crosses 16:00 with one endpoint on each ring](docs/media/editor-en.png)

- **Missed a session?** Click a gap on a ring or choose **Add Session**.
- **Wrong time of day?** Drag the whole arc. Hold Option for adjustments down to the second.
- **Made a mistake?** Undo with `⌘Z` or redo with `⇧⌘Z`. StudyTimer keeps up to 20 edits while the app is running. Pause before editing an active session.

## Trends and insights

Choose **Last 7 Days**, **This Week** or **Month**. A dashed line marks your daily goal if you set one. Goals are off by default on a fresh install. Hover over a bar to see that day's sessions below the chart, or click it to open the timeline.

![Monthly study time with the selected day's clock rings and sessions](docs/media/trends-en.png)

**When do you study most?** Open **Insights**. In this example, mornings account for 79% of the 33h 25m logged over seven days. You can also see your longest session, how often you reached your goal and how this period compares with the previous one.

![Insights showing study time by time of day over the last seven days](docs/media/insights-en.png)

Daily averages include days without sessions and exclude future dates. Gaps count all time between consecutive sessions on the same study day, including meals and classes.

## FAQ

<details>
<summary><strong>Which day does a late-night session belong to?</strong></summary>

A study day starts at **04:00 local time**. Tuesday at 01:00 still counts toward Monday. Weeks start on Monday.

At 04:00 the timer saves and stops, clearing the pause duration and the previous countdown target. If the Mac was asleep or the app was closed, StudyTimer handles the boundary on wake or launch.

Short-session cleanup is on by default. It removes complete sessions under one minute from past study days. You can also clear today's saved short sessions from Timeline. Cleanup cannot be undone.

</details>

<details>
<summary><strong>What happens if my Mac sleeps, goes offline or quits?</strong></summary>

- Locking the screen alone does not pause timing if the display stays on and the Mac stays awake.
- **Settings → General** has separate auto-pause options for sleep and network loss. Fresh installs pause when the display or Mac sleeps. You can time sessions offline. Upgrades retain the previous network behavior.
- Quitting saves and pauses. During a session, the app saves a checkpoint every 15 seconds. After an unexpected quit, it recovers to the latest checkpoint.
- If the clock moves backward, check the affected session under **Needs review** and correct its times.

</details>

<details>
<summary><strong>How do I back up my data or move to a new Mac?</strong></summary>

Under **Settings → Data**, use **Back Up** to export a JSON file with sessions, entries awaiting review, timer state and preferences. On the new Mac choose **Restore**. Use **Export CSV** for spreadsheets.

Restore replaces current data after saving a snapshot, clears undo history and leaves the timer paused. Automatic backups retain seven daily backups and ten snapshots taken before changes. Use **Show Backups** to open the folder.

The local database lives at `~/Library/Application Support/StudyTimer/history.sqlite3`.

</details>

<details>
<summary><strong>Which keyboard shortcuts are available?</strong></summary>

| Shortcut | Action |
| --- | --- |
| `⌃⇧⌘P` | Start, pause or resume from any app |
| `⌘0` | Open the floating controls |
| `⌘1` | Open Statistics |
| `⌘,` | Open Settings |
| `⌘Z` / `⇧⌘Z` | Undo or redo |
| `←` / `→` and Return | Choose and open a day when the trend chart has focus |

Choose `⌥⌘T`, `⌃⌥S` or Off in **Settings → General**. If another app has the shortcut, use the right half of the timer. Global timer shortcuts are disabled while editing a session or confirming a change.

</details>

<details>
<summary><strong>Build and test from source</strong></summary>

Use an Apple Silicon Mac with Xcode 26 or the equivalent Command Line Tools and the macOS 26 SDK.

```sh
git clone https://github.com/Harry6400/study-timer.git
cd study-timer
./scripts/test.sh
./scripts/build-app.sh
```

The build script prints the app path. Set `STUDYTIMER_BUILD_ROOT` to choose a build directory. To try the English controls with an isolated, empty database, substitute the printed app path below.

```sh
open -n /path/to/StudyTimer.app --args --data-directory "$(mktemp -d)" --english --controls
```

Run `./scripts/package-release.sh` to build and verify the DMG, ZIP and SHA-256 checksums. The output defaults to `dist/`. Set `STUDYTIMER_RELEASE_DIR` to change it. Version tags matching `v*.*.*` trigger a draft release on GitHub Actions.

</details>

---

<sub>Screenshots show StudyTimer v0.3.0 with isolated sample data.</sub>

[MIT License](LICENSE) © 2026 Harry6400
