<p align="center">
  <img src="PencilsDown/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width="128" alt="PencilsDown icon">
</p>

<h1 align="center">PencilsDown</h1>

<p align="center">A simple, free, flexible Pomodoro-style app for macOS that actually makes you take the break.</p>

---

I got frustrated after trying a few other Pomodoro apps. None of them had everything I wanted, so I made my own. Now I'm giving it away for free.

When I get "locked in" on a task, hours can fly by before I realise it. PencilsDown "forces" you to take regular breaks and step away from the screen. It's better for your body and your mind.

Enjoy!
— loopfold

## How it works

1. **Work.** A small countdown sits in the top-right corner of your screen. It floats over everything, including full-screen apps, and clicks pass straight through it.
2. **Get warned.** A sound plays and the countdown turns amber, then red, as the break gets close. In the last few seconds it ticks and grows so you can't miss it.
3. **Take the break.** When the timer hits zero, a green overlay covers every screen. The Dock, menu bar, ⌘-Tab and Force Quit are blocked. A random prompt suggests what to do, like "Stand up and stretch".
4. **Come back.** When the break ends you get a welcome-back message and a big green **Start** button. The next work period begins only when you press it, so the app won't run a session while you're away at lunch.

## Screenshots

**The corner countdown** stays small while you work, then changes colour and grows as the break gets close.

<img src="docs/screenshots/countdown.png" alt="Corner countdown in four stages: working, first warning, second warning, final seconds" width="100%">

**The break screen** covers every display. The only control is a small Emergency button you have to press and hold.

<img src="docs/screenshots/break.png" alt="Green break screen with a 07:42 countdown, the prompt 'Stand up and stretch' and an Emergency button" width="100%">

**When the break ends**, you get a welcome-back message and the next session waits for you.

<img src="docs/screenshots/start.png" alt="Break-over screen saying 'Let's get back into it' above a large dark green Start button" width="100%">

**Settings** let you tune it to the way you work.

<table>
  <tr>
    <td><img src="docs/screenshots/settings-timer.png" alt="Timer settings"></td>
    <td><img src="docs/screenshots/settings-sounds.png" alt="Sound settings"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/settings-appearance.png" alt="Appearance settings"></td>
    <td><img src="docs/screenshots/settings-break.png" alt="Break settings"></td>
  </tr>
</table>

## Features

- Lives in the menu bar, with no Dock icon.
- Work and break lengths you can set, with two warnings and a final countdown.
- Any system sound or your own audio file for each alert, plus volume and mute.
- Break prompts and welcome-back messages you can edit; one is picked at random each time.
- The break tint colour, overlay opacity and countdown text size are all adjustable.
- Covers every connected display, including displays plugged in during a break.
- Smart about being away:
  - If you step away for at least the break length, that counts as your break.
  - Sleep is handled the same way.
  - Watching a video doesn't count as being away.
- An **Emergency** button for real emergencies: press and hold it for 3 seconds. You can also make it ask you to type a phrase.
- Light on resources: under 1% CPU and about 40 MB of memory.
- No accounts, no tracking, no network access.

## Requirements

- macOS 26 or later.
- Xcode 26 or later, and [XcodeGen](https://github.com/yonaskolb/XcodeGen), to build from source.

## Install

### Download (easiest)

1. Download **PencilsDown-x.y.zip** from the [latest release](https://github.com/loopfold/PencilsDown/releases/latest).
2. Unzip it and drag **PencilsDown.app** into your **Applications** folder.
3. Open it. macOS will say it can't verify the developer, because the app isn't notarised (that needs a paid Apple account). Click **Done**.
4. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to PencilsDown, then confirm. You only need to do this once per version.

If you'd rather use Terminal, this removes the download block in one step:

```bash
xattr -dr com.apple.quarantine /Applications/PencilsDown.app
```

### Build from source

If you'd rather build it yourself:

```bash
brew install xcodegen
git clone https://github.com/loopfold/PencilsDown.git
cd PencilsDown
xcodegen generate
```

Open `PencilsDown.xcodeproj` in Xcode. Under **Signing & Capabilities**, pick your own team; a free Apple ID works. Then build. To build from the command line instead and install to Applications:

```bash
xcodebuild -scheme PencilsDown -configuration Release -derivedDataPath build.noindex \
  DEVELOPMENT_TEAM=<your-team-id> build
cp -R build.noindex/Build/Products/Release/PencilsDown.app /Applications/
open /Applications/PencilsDown.app
```

### First launch

PencilsDown asks for **Accessibility** access. To grant it, go to System Settings → Privacy & Security → Accessibility.

- **With access:** the break screen also blocks system shortcuts such as Mission Control, Spotlight and switching Spaces.
- **Without access:** the break screen still works, just with a lighter lock.

When you install a new version (or rebuild with a different signing identity), macOS may forget the permission. If the lock feels lighter than before, remove PencilsDown from the Accessibility list and add it again.

## Settings

Open the menu bar icon and choose **Settings…** (⌘,).

| Tab | What you can change |
| --- | --- |
| **Timer** | Work period, break period, warnings, final countdown, counting idle time as a break, start at login, restore defaults |
| **Sounds** | Warning, tick and break-end sounds (system or custom file), volume, mute |
| **Appearance** | Corner countdown visibility, size and opacity, time in the menu bar, break tint colour and opacity |
| **Break** | Break prompts, welcome-back messages, emergency hold time and phrase |

Timing changes apply from the next cycle. Sound and appearance changes apply straight away.

## Good to know

- **It's not a security tool.** Anyone determined can get around it, for example by holding the power button. It's there to add friction, not to be a prison.
- **Pausing is deliberate.** You can pause from the menu during work time, but not during a break, and pausing or quitting asks you to confirm.
- **There's no snooze, on purpose.**

## Building the icon

The app icon comes from `Design/icon-source.jpg`. To regenerate every size after changing it:

```bash
swift scripts/make-icon.swift Design/icon-source.jpg
```

## License

[MIT](LICENSE). Free to use, change and share.

## Updating the screenshots

The screenshots are rendered from the app's real views, using the built-in default settings:

```bash
swiftc -O -swift-version 6 -default-isolation MainActor -o build.noindex/screenshots \
  scripts/screenshots/main.swift PencilsDown/{BreakController,OverlayController,Settings,SoundPlayer,TimerEngine}.swift \
  && build.noindex/screenshots docs/screenshots
```

## Making a release

```bash
scripts/release.sh
```

This builds a universal (Apple Silicon + Intel), ad-hoc signed app and zips it into `build.noindex/release/`, ready to attach to a GitHub release.
