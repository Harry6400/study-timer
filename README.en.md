<p align="center"><img src="docs/media/icon.png" width="86" alt=""></p>

<h1 align="center">StudyTimer</h1>

<p align="center"><a href="README.md">简体中文</a>　·　English</p>

<p align="center">
  <strong>A floating study timer for Mac that stays in view while you work.</strong><br>
  Count up or down, see your day on two clock rings and review a year of study on a heatmap.<br>No account required. Your history stays on your Mac.
</p>

<p align="center">
  <a href="https://github.com/Harry6400/study-timer/releases/latest/download/StudyTimer-macOS-arm64.dmg"><strong>Download for Mac · DMG</strong></a>　·　
  <a href="https://github.com/Harry6400/study-timer/releases/latest/download/StudyTimer-macOS-arm64.zip">Download ZIP</a>　·　
  <a href="https://github.com/Harry6400/study-timer/releases/tag/v0.3.1">Release notes</a>　·　
  <a href="https://github.com/Harry6400/study-timer/issues">Report an issue</a>
  <br>
  <sub>v0.3.1　·　Apple Silicon (M-series) Mac　·　macOS 26 or later</sub>
</p>

<p align="center">
  <img src="docs/media/controls-en.png" width="380" alt="Choose Stopwatch, a quick timer or a custom duration">
  <img src="docs/media/pause-en.png" width="380" alt="A 25-minute timer paused with 19 minutes and 32 seconds remaining">
</p>

**New in v0.3.1**　[Yearly heatmap and weekly report](#study-review) · [Split and merge](#edit-a-session) · [Desktop widget](#adjust-the-floating-timer) · [Idle reminders](docs/media/settings-en.png)

**First time here?** Click the left half to choose a duration and start timing. Click the right half to pause or resume. Open **Statistics** to see your day on a timeline.

**Switch languages** with **中文** or **EN** at the top right of the main window. To follow your Mac’s preferred language, go to **Settings → General → Language** (设置 → 通用 → 语言) and select **System Default**. StudyTimer uses Simplified Chinese if your primary language is Chinese and English otherwise.

<p align="center">
  <a href="#get-started">Get started</a>　·　
  <a href="#review-a-day">Review a day</a>　·　
  <a href="#edit-a-session">Edit a session</a>　·　
  <a href="#trends-and-insights">Trends and insights</a>　·　
  <a href="#study-review">Study review</a>　·　
  <a href="#faq">FAQ</a>
</p>

## Get started

1. Open the DMG, drag `StudyTimer.app` into Applications and launch it there. If you downloaded the ZIP, unzip it first.
2. Click the **left half** of the timer. Pick **Stopwatch**, **15m**, **25m** or **45m** and press Return. For a 90-minute session, choose **Custom** and enter `90` or `1:30:00`.
3. Click the **right half** to pause. Click again when you return. You can also use `⌃⇧⌘P` from another app.

> [!IMPORTANT]
> **Upgrading?** Export a JSON backup from **Settings → Data → Back Up** first. In v0.2.0, look for **完整备份** under **设置 → 学习数据**. Quit the old app to save and pause the timer, then replace it in Applications. StudyTimer keeps your local history and preferences. If short-session cleanup is enabled, StudyTimer permanently removes sessions shorter than one minute from past study days when it starts.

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

- Drag the left half to move the timer or an edge to resize it. Click **Today** to show or hide your total. Use the pin to keep the timer on top. Press `Esc` to close the controls while timing continues.
- Click the menu bar timer for quick controls. Right-click or Control-click for the menu, where you can hide the floating timer, open Statistics or quit.
- Under **Settings → Appearance & Presets**, enable edge snapping, fade the timer when the pointer comes near, or let both windows follow your Mac’s appearance. Clicking the sun or moon switches back to manual control.
- Type a value or hold the minus or plus button to adjust any of the three [quick timers](docs/media/presets-en.png) from 1 to 180 minutes. Click **Show Floating Timer** or press `⌘0` to return to the controls.

Enable **Show desktop widget** on the same page to see today’s total and the past seven days. Drag it to move it, click play to start or pause, or use the chart button to open Statistics. The widget runs while StudyTimer is open.

<p align="center">
  <img src="docs/media/widget-en.png" width="296" alt="Desktop widget with today's total, a seven-day chart and a play button">
</p>

## Review a day

Open **Statistics → Timeline** and pick a date. The example below shows **8h 9m** across nine sessions. The left ring covers 04:00–16:00 and the right ring continues to 04:00 the next day. Hover over the **15:39–16:46** row to highlight both parts of that session.

![Timeline with a calendar, daily goal, daylight-colored clock rings and nine sessions](docs/media/timeline-en.png)

Click the palette to choose **Cycle**, **Daylight** or **Coast**. Cycle rotates colors between sessions. Daylight is brighter during the day and darker at night. Coast uses blues and greens. On busy days, collapse the rings, sort newest first or click **Latest** to jump to your last session.

## Edit a session

**Walked away without pausing?** Turn on **Idle reminder** in [Settings → General](docs/media/settings-en.png) and choose an interval between 5 and 60 minutes. When you return, keep timing if you were reading on paper, or choose **Pause and review**. Only saving an edit shortens the session. This option is off by default and reads only the system’s idle duration.

**Counted an extra 25 minutes?** Click the pencil beside the session. Drag the end marker from 16:46 to 16:21 to shorten the session from 67 to 42 minutes. You can also type a duration or use the minus and plus buttons beside either time. Hold Option for one-second adjustments.

![Editing a session across 16:00 with a handle on each ring and minus and plus buttons for each time](docs/media/editor-en.png)

- **Missed a session?** Click a gap on either ring or choose **Add Session**. Drag the whole arc to shift it without changing its length. The end marker stops at the current time.
- **Switched tasks mid-session?** Expand a row or right-click it and choose **Split**. Drag the divider to preview the two durations, or choose **Halve**.
- **Paused by mistake?** Select **Merge with next** on the earlier session. The orange stripes show the gap that will count toward study time. In the example, the two sessions total 1h 51m. Including the 1h 49m gap brings the total to 3h 40m. Leave the sessions separate if you took a break.

<p align="center">
  <a href="docs/media/split-en.png"><img src="docs/media/split-en.png" width="410" alt="Dividing a 67-minute session into 45m 19s and 21m 41s"></a>
  <a href="docs/media/merge-en.png"><img src="docs/media/merge-en.png" width="410" alt="Orange stripes mark the 1h 49m gap that merging would add"></a>
</p>

Undo a split or merge in one step with `⌘Z`. Redo with `⇧⌘Z`. StudyTimer keeps the last 20 edits while the app is running. Pause before editing an active session.

## Trends and insights

Choose **Last 7 Days**, **This Week** or **Month**. The dashed line follows the goal in effect each day. Hover over a bar to see the sessions below, or click to open that date on the timeline. Your selection stays in place when you switch back.

![Light mode monthly chart with December 19 selected and its nine sessions below](docs/media/trends-en.png)

Open [Insights](docs/media/insights-en.png) for a breakdown by time of day, days on target and your longest session. In the example, mornings account for 34.8% of the 32h 35m logged over seven days. Daily averages include days without sessions and exclude future dates. Gaps include all time between consecutive sessions on the same study day.

## Study review

In **Statistics → Review**, choose a year, a term, a custom date range or all your history. In **Year**, each heatmap square represents one day. Click it to see that day’s timeline. **Term** starts in February or August by default. Adjust the dates to match your academic calendar.

![Yearly heatmap, study patterns, personal records, weekly comparison and current goals](docs/media/review-en.png)

- **When do I usually study?** See the median first start and last finish across active days, plus the median session length. Personal records include your longest day, longest session and longest streak of meeting your daily goal.
- **How does this week compare?** The weekly report compares both weeks up to the same day and time. Here, 32h 35m this week versus 32h 16m last week puts you 19 minutes ahead. The weekly report and current goals always show the current period.
- **Will a new goal change past results?** Open [Goal](docs/media/goals-en.png) to set daily, weekly and monthly targets. Type a duration or adjust it in 15- or 30-minute steps. Changes take effect at 04:00 on the current study day, Monday of this week or the first of this month. Earlier goals stay in place. Your previous daily goal applies until the first change. Days without a goal are excluded from the goal count. Goals are off by default on a fresh install.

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

In **Settings → General**, click **Record** and press your preferred combination. Press `Esc` to cancel. StudyTimer flags reserved shortcuts and conflicts. You can also choose `⌥⌘T`, `⌃⌥S` or Off. Global shortcuts are temporarily disabled while editing or confirming a change.

</details>

<details>
<summary><strong>How do I check for updates? Does StudyTimer upload my history?</strong></summary>

Click **Check for Updates** at the bottom of **Settings → General** to query GitHub for the latest public release. This request does not include study records. StudyTimer never downloads or installs updates automatically.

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

The build script prints the app path. Set `STUDYTIMER_BUILD_ROOT` to choose a build directory. Run `./scripts/build-preview.sh` for a separate preview in `dist/` with sample data in `.runtime/preview-031/`. It checks for shortcut conflicts without registering a global shortcut.

To try the English controls with an isolated, empty database, substitute the printed app path below.

```sh
open -n /path/to/StudyTimer.app --args --data-directory "$(mktemp -d)" --english --controls
```

Run `./scripts/package-release.sh` to build and verify the DMG, ZIP and SHA-256 checksums. The output defaults to `dist/`. Set `STUDYTIMER_RELEASE_DIR` to change it. Version tags matching `v*.*.*` trigger a draft release on GitHub Actions.

</details>

---

<sub>Screenshots show StudyTimer v0.3.1 with isolated sample data. Preview mode only checks shortcut conflicts. The installed app registers your chosen global shortcut on launch.</sub>

[MIT License](LICENSE) © 2026 Harry6400
