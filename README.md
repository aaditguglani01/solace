# Solace

**A free, minimalist study companion for Mac.**

[![Download](https://img.shields.io/badge/Download-Solace.zip-white?style=for-the-badge&labelColor=black)](https://github.com/aaditguglani01/solace/releases/latest/download/Solace.zip)
[![Downloads](https://img.shields.io/github/downloads/aaditguglani01/solace/total?style=for-the-badge&label=downloads&color=white&labelColor=black)](https://github.com/aaditguglani01/solace/releases)
[![Release](https://img.shields.io/github/v/release/aaditguglani01/solace?style=for-the-badge&color=white&labelColor=black)](https://github.com/aaditguglani01/solace/releases/latest)

Solace keeps a student's day in one calm, pitch-black window. You can plan your syllabus subject by subject and track every chapter and revision with live progress percentages. A timer, Pomodoro or stopwatch keeps you on task, and you can see how many days are left until your next exam. You can also keep separate to-do lists for school and everything else.

There are no accounts, no ads and no internet connection. Everything stays on your Mac.

*Designed and developed by **Aadit Guglani**. Built with AI-assisted development (Claude by Anthropic).*

<p align="center"><img src="glow.png" alt="Solace timer with the ambient glow around the screen edges" width="820"><br><sub>Focus timer with the ambient glow on.</sub></p>

| Home | Habit tracker |
|---|---|
| <img src="home.png" alt="Home with day rings, today's plans and stats" width="400"> | <img src="habits.png" alt="Monthly habit sheet with pass days" width="400"> |

| Planner | Year |
|---|---|
| <img src="planner.png" alt="Month planner" width="400"> | <img src="year.png" alt="Year page with vision and goals" width="400"> |

| Syllabus | Notch timer |
|---|---|
| <img src="syllabus.png" alt="Syllabus tracker with chapter progress" width="400"> | <img src="notch.png" alt="Timer next to the MacBook notch, expanded on hover" width="400"> |

---

## Features

### 🏠 Home
- **Day rings** for study, habits, today's plan and syllabus progress.
- Today's plans, what's coming up this week, your next exam, study streak and pass status at a glance.

### 📅 Planner
- **Month** calendar and **Week** board. Add anything to any day, with an optional time, length and subject.
- Repeating plans (daily, weekdays, weekly). Drag plans between days. Unfinished plans wait under "From earlier".
- ▶ starts a timer for a plan, already tagged to its subject.

### ⏱ Time
- **Timer**, **Pomodoro** and **Stopwatch**, with +5 minutes and laps.
- **Focus mode:** full screen, just the timer, with optional brown, pink or white noise.
- **Exams:** "89 days until Boards" in big type.
- **Stats:** today, week, month and all time, a lifetime heatmap, every session per day (delete accidental ones, with undo), streaks and time per subject.

### ✅ Habits
- A **monthly habit sheet**: tick boxes for every day, % and bars for each habit, and daily totals underneath.
- Change your habits month by month (e.g. boards habits until March, summer habits after). Earlier months stay as they were.
- **Pass days:** you decide what counts, e.g. 6 of 7 habits, specific habits done, or 8 hours studied.

### 📚 Syllabus
- Subjects and chapters, revision columns, per-subject and overall %.
- **Revisit queue:** finished chapters you haven't tested yourself on recently come back.
- **🎲 Pick for me:** a random chapter to study or revise.
- **Mock tests:** log scores and see your trend per subject.

### ⭐ Year
- Your **vision line** and **goals of the year** (as many as you like), many of them filling in automatically.
- **Year in pixels**, a **weekly review**, and **milestones** you can edit.

### ✨ Ambient light and notch
- A glow around your screen that follows your Apple Music album colours and pulses to the beat (also works with Spotify), follows your Pomodoro, and flashes when a timer ends.
- The **notch** shows your timer, the song playing (with controls) or days to your next exam.

### 🎨 Themes
- Midnight, Ocean, Wine, Sage, Ember, Dusk or your own colours, glass cards and dot-matrix numbers.

### ⌨️ Shortcuts
| Key | Action |
|---|---|
| ⌘1 – ⌘8 | Home · Planner · Time · Habits · To-Do · Syllabus · Ambient · Year |
| Space | Start / pause the timer |
| ⇧⌘F | Focus mode (Esc to leave) |
| ⌘N | New to-do |
| ⌘, | Settings |

---

## Download & install

**Requirements:** macOS 15 or newer and an Apple Silicon Mac (M1 or later).

1. Download **[Solace.zip](https://github.com/aaditguglani01/solace/releases/latest/download/Solace.zip)** (latest release).
2. Double-click it to unzip, then drag **Solace** into **Applications**.
3. Open Solace. macOS will say it can't verify the developer, because Solace is a free student project and isn't notarized by Apple. Click **Done**.
4. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. You only need to do this once.

When asked, allow these optional permissions:
- **Apple Music control:** reads the song and album cover for the glow.
- **System Audio Recording:** measures loudness so the glow can pulse to the beat. Nothing is recorded or saved.
- **Notifications:** timer alerts.

## Privacy

Solace has no network code at all. There are no accounts, analytics or tracking. Your lists, syllabus, exams and study time are stored as small files in `~/Library/Application Support/Solace` on your Mac. Use **File → Export Backup** to move them to another Mac.

## Build from source

Requires Apple's free Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/aaditguglani01/solace.git
cd solace
./build.sh          # → build/Solace.app and build/Solace.zip
```

## Credits

Designed and developed by **Aadit Guglani**. The code was written with AI assistance (Claude by Anthropic).

## License

[MIT](LICENSE) © 2026 Aadit Guglani. You're free to use and modify Solace. Copies must keep the copyright notice.
