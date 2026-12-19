<p align="center">
  <img src="docs/media/icon.png" width="86" alt="">
</p>

<h1 align="center">StudyTimer · 学习计时器</h1>

<p align="center">简体中文　·　<a href="README.en.md">English</a></p>

<p align="center">
  <strong>学习时看一眼悬浮窗，结束后看清时间花在哪儿。</strong><br>
  Mac 原生应用，支持正计时和倒计时。无需账号，学习记录留在本机。
</p>

<p align="center">
  <a href="https://github.com/Harry6400/study-timer/releases/latest/download/StudyTimer-macOS-arm64.dmg"><strong>下载 Mac 版 · DMG</strong></a>　·　
  <a href="https://github.com/Harry6400/study-timer/releases/latest/download/StudyTimer-macOS-arm64.zip">下载 ZIP</a>　·　
  <a href="https://github.com/Harry6400/study-timer/releases/tag/v0.3.0">更新说明</a>　·　
  <a href="https://github.com/Harry6400/study-timer/issues">反馈问题</a>
  <br>
  <sub>v0.3.0　·　Apple Silicon（M 系列）Mac　·　macOS 26 或更高版本</sub>
</p>

<p align="center">
  <img src="docs/media/controls-zh.png" width="380" alt="选择正计时、快捷时长或自定义">
  <img src="docs/media/pause-zh.png" width="380" alt="暂停时查看已专注时间和剩余时间">
</p>

**第一次用？** 点悬浮窗左半边选时长并开始计时，点右半边暂停或继续。点「学习统计」打开时间轴，查看一天的学习记录。

**切换语言**　主窗口右上角点「中文」或「EN」即可切换。想跟随系统，打开「设置 → 通用 → 语言」。首次安装时，中文系统使用简体中文，其他系统使用英文。

<p align="center">
  <a href="#开始计时">开始计时</a>　·　
  <a href="#回看一天">回看一天</a>　·　
  <a href="#修改记录">修改记录</a>　·　
  <a href="#趋势与分析">趋势与分析</a>　·　
  <a href="#常见问题">常见问题</a>
</p>

## 开始计时

1. 打开 DMG，把 `StudyTimer.app` 拖进「应用程序」，再从那里打开。下载 ZIP 的话，先解压再拖入。
2. 点悬浮窗**左半边**，选「正计时」或「15 分」「25 分」「45 分」，按回车开始。想学一个半小时，选「自定义」，输入 `90` 或 `1:30:00`。
3. 离开时点**右半边**暂停，回来再点一次。在别的应用里也可以按 <kbd>⌃ Control</kbd> + <kbd>⇧ Shift</kbd> + <kbd>⌘ Command</kbd> + <kbd>P</kbd>。

> [!IMPORTANT]
> **从旧版升级前**，建议先在旧版设置中点「完整备份」导出 JSON，再退出旧版并替换应用。v0.2.0 的按钮在「学习数据」下，v0.3.0 在「数据」页。开启短记录清理时，应用启动后会清理已结束学习日中完整时长不足 1 分钟的记录，这项清理无法撤销。正常替换应用会保留其余记录和设置。

<details>
<summary><strong>首次打开被 macOS 拦截？</strong> 查看签名说明和下载校验方法</summary>

下载版使用本地签名，尚未经过 Apple 公证。请确认安装包来自本项目的 [GitHub Releases](https://github.com/Harry6400/study-timer/releases)，并阅读 [Apple 的安全说明](https://support.apple.com/zh-cn/102445)。确认信任后，可在「系统设置 → 隐私与安全性」中查看该应用的打开选项。

把最新版安装包和 [SHA256SUMS.txt](https://github.com/Harry6400/study-timer/releases/latest/download/SHA256SUMS.txt) 放在同一目录，在该目录运行下面的命令。已下载的文件应显示 `OK`。

```sh
shasum -a 256 -c SHA256SUMS.txt --ignore-missing
```

</details>

### 暂停时，刚才学的时间去哪了？

| 计时方式 | 点暂停后 | 再点继续 |
| --- | --- | --- |
| 正计时 | 保存刚才这一段，主读数回到 `00:00` | 从零开始新的一段，今日累计接着加 |
| 倒计时 | 保存已学时长，保留剩余时间 | 比如 25 分钟学了 6 分钟，从 `19:00` 继续 |

暂停期间不计入学习时长。手动暂停后，悬浮窗上方先显示刚记录了多久，随后显示暂停原因和已暂停时间。同一学习日内重新打开，仍能看到之前暂停了多久。

倒计时结束后可以再来一轮、换一个时长，或休息 5 分钟。休息不计入学习时长，结束后也不会自动开始下一轮。

### 调整悬浮窗

- 鼠标移到按钮上会显示轮廓。点「今日」显示或隐藏累计时间，点图钉切换置顶。
- 拖动左半边移动计时器，拖动边缘缩放。点「收起」或按 `Esc` 只关闭面板，计时继续。
- 在「设置 → 外观与预设」修改三个快捷时长（各 1–180 分钟）。启用每日目标后，可在今日小框显示进度。
- 主窗口的太阳或月亮按钮只切换主窗口的深浅外观。点底部「打开悬浮计时器」或按 `⌘0` 直接回到桌面计时器。

[查看通用设置界面](docs/media/settings-zh.png)

## 回看一天

新用户默认不设每日目标，升级会保留已有目标。

打开「统计 → 时间轴」，从左侧日历选一天。下图的 **4 小时 32 分** 分成了 5 段。点开一行可以看到精确到秒的起止时间。

![12 月 19 日的时间轴，左侧显示每日目标和日历，右侧两只圆环下方列出 5 段学习记录](docs/media/timeline-zh.png)

左环从凌晨 4 点走到下午 4 点，右环接着走到次日凌晨 4 点。把鼠标移到 **15:40–16:45** 这一行，两只环上的紫色弧段会一起亮起。它们属于同一条记录。

## 修改记录

**忘了暂停，多记了 25 分钟？** 点记录旁的铅笔。在下图这条记录里，把结束手柄从 16:45 拖回 16:20，确认时长从 65 分钟变成 40 分钟后点「保存」。也可以直接输入时长，结束时间会随之更新。

![编辑一段从 15:40 到 16:45 的学习记录，起止手柄分别位于两只圆环上](docs/media/editor-zh.png)

- **忘了开计时器**，点圆环上的空白处或右上角「补记」。
- **整段时间记偏了**，拖动整段圆弧。按住 ⌥ Option 可以细调到秒。
- **改错了**，按 `⌘Z` 撤销，按 `⇧⌘Z` 重做。当前运行期间保留最近 20 步。要修改正在计时的记录，请先暂停。

## 趋势与分析

切到「趋势」，选近 7 天、当周或整月。点「目标」设置时长，虚线标出目标，亮色柱表示当前查看的日期。鼠标移到某一天，下方就会显示当天的时间轴和记录。移开后详情会保留，点击柱子可进入当天。

![月度柱状图和选中日期的圆环与学习记录](docs/media/trends-zh.png)

**这周什么时候学得最多？** 点「分析」。下图这 7 天一共学了 33 小时 25 分，其中上午占 79%。还可以查看最长连续学习时长、达标天数，以及和上周同期的差值。

![近 7 天的学习分析，按时段汇总学习时长和占比](docs/media/insights-zh.png)

日均包含没有记录的日子，未来日期不参与计算。「记录间隔」只统计同一学习日内相邻记录之间的空档，其中可能包括吃饭、上课或外出。

## 常见问题

<details>
<summary><strong>凌晨还在学习，算哪一天？为什么短记录消失了？</strong></summary>

学习日从凌晨 **04:00** 开始。周二凌晨 1 点仍计入周一，一周从周一开始。

到 04:00，应用保存当前时段并停止计时，清空暂停时长和旧倒计时目标。倒计时若提前结束，只记到原定结束时刻。休眠或退出期间跨日，唤醒或重新打开时会补做结算。

「设置 → 数据」中的短记录清理默认开启。开启时，结算会删除已结束学习日中不足 1 分钟的完整记录。今天已保存的短记录也可在「时间轴」的学习记录标题旁手动清除。清理按整条记录的时长判断，无法撤销。

</details>

<details>
<summary><strong>合盖、息屏、断网或退出后，还会继续计时吗？</strong></summary>

- 只锁屏，屏幕仍亮且 Mac 保持唤醒时，计时继续。
- 在「设置 → 通用」可以分别控制息屏或休眠、断网时是否自动保存并暂停。新安装默认只在息屏或休眠时暂停，旧版升级保留原有行为。离线也能计时。
- 正常退出会保存并暂停。计时中每 15 秒保存一次进度，意外退出后会恢复到最近一次保存的位置。
- 系统时间回拨时，应用暂停并保留已学时长。到「待校对」里移动整段记录，确认起止时间后归档。

</details>

<details>
<summary><strong>学习记录存在哪里？换电脑怎么迁移？</strong></summary>

在旧 Mac 的「设置 → 数据 → 完整备份」导出 JSON，在新 Mac 选择「恢复备份」。JSON 包含学习记录、待校对记录、计时读数和偏好设置。想用表格分析时，另选「导出 CSV」。

恢复会替换已有数据。应用会先保存操作前快照，恢复后计时保持暂停，撤销历史清空。

本地数据库是 `~/Library/Application Support/StudyTimer/history.sqlite3`。自动备份默认开启，保留最近 7 个学习日的每日备份和最近 10 份操作前快照。在「设置 → 数据 → 打开备份文件夹」里可以找到它们。

</details>

<details>
<summary><strong>有哪些快捷键？全局快捷键没反应怎么办？</strong></summary>

| 快捷键 | 操作 |
| --- | --- |
| `⌃⇧⌘P` | 全局开始正计时、暂停或继续 |
| `⌘0` | 直接展开桌面悬浮计时器 |
| `⌘1` | 打开学习统计 |
| `⌘,` | 打开设置 |
| `⌘Z` / `⇧⌘Z` | 撤销 / 重做，编辑文字时优先处理文字 |
| `←` / `→`、回车 | 趋势图获得焦点后切换日期、打开当天详情 |

在「设置 → 通用」可以改用 `⌥⌘T`、`⌃⌥S` 或停用全局快捷键，也能设置登录时启动。编辑记录或确认操作时，全局快捷键会暂时停用。若菜单栏显示「快捷键不可用」，可点悬浮窗右半边操作。

</details>

<details>
<summary><strong>从源码构建与验证</strong></summary>

项目使用 Swift、AppKit、SwiftUI 和系统 SQLite。开发环境需要 Apple Silicon Mac、macOS 26+，以及带 macOS 26 SDK 的 Xcode 26 或相应的 Command Line Tools。

```sh
git clone https://github.com/Harry6400/study-timer.git
cd study-timer
./scripts/test.sh
./scripts/build-app.sh
```

构建脚本会打印应用路径，默认在系统临时目录生成缓存和应用。可用 `STUDYTIMER_BUILD_ROOT` 指定构建目录。退出原应用后，可用 `./scripts/build-app.sh --install` 安装到「应用程序」。

用独立数据目录预览统计窗口时，把下方路径替换为刚构建的应用路径。

```sh
open -n /path/to/StudyTimer.app --args --data-directory "$(mktemp -d)" --statistics
```

运行 `./scripts/package-release.sh` 会读取应用版本，生成并校验 DMG、ZIP 和 SHA-256 文件。输出默认在 `dist/`，可通过 `STUDYTIMER_RELEASE_DIR` 指定目录。GitHub Actions 会在主分支和 PR 上测试并构建，匹配应用版本的 `v*.*.*` 标签会触发 Release 草稿打包。

</details>

---

<sub>截图来自 StudyTimer v0.3.0，使用独立的示例数据。</sub>

[MIT 许可证](LICENSE) © 2026 Harry6400
