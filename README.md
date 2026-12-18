<p align="center">
  <img src="docs/media/icon.png" width="128" alt="SnowyCat icon">
</p>

<h1 align="center">SnowyCat</h1>

<p align="center">
  <i>A cosy winter for your desktop.</i><br>
  Gentle snow that piles up on your windows, a crackling pixel-art fireplace,<br>
  and four little pixel pets who live along the bottom of your screen.
</p>

<p align="center">
  <a href="https://github.com/VicChorn/SnowyCat/releases/latest/download/SnowyCat-macOS.dmg"><img src="https://img.shields.io/badge/Download_for-macOS-1f2a52?style=for-the-badge&logo=apple&logoColor=white" alt="Download for macOS"></a>
  &nbsp;
  <a href="https://github.com/VicChorn/SnowyCat/releases/latest/download/SnowyCat-Windows.zip"><img src="https://img.shields.io/badge/Download_for-Windows-1f2a52?style=for-the-badge&logo=windows&logoColor=white" alt="Download for Windows"></a>
</p>

<p align="center">
  <a href="https://vicchorn.github.io/SnowyCat/">Website</a> ·
  <a href="https://github.com/VicChorn/SnowyCat/releases">All releases</a> ·
  <a href="#how-to-install-and-launch">How to install</a> ·
  <a href="#meet-the-pets">Meet the pets</a> ·
  Free and open source (MIT)
</p>

<p align="center">
  <img src="docs/media/snow-desktop.gif" alt="Gentle snow over a desktop with a Swiss mountain village wallpaper, building up on two windows; one window is shaken and the snow falls off" width="960">
</p>

<p align="center"><sub>Just the snow, at the gentle default amount. Snow builds up on your windows and along the bottom of the screen; shake a window and it tumbles off. (Sped up for the demo; in real life it takes a few minutes. <a href="docs/media/snow-desktop.mp4">Smoother MP4</a>.)</sub></p>

## Turn on the friends

<p align="center">
  <img src="docs/media/hero.gif" alt="Snow piling up on windows, a fireplace, two cats, a corgi and a bear" width="960">
</p>

Switch on a fireplace and up to four pets in Settings: **Lana** and **Tory** the cats, **Biscuit** the corgi and **Mishytka** the bear. Stroke them with the cursor and they purr, click them and they answer, pick them up and drop them. Every few minutes they meet up for a hug, a chase, a shared pot of honey or a nap in a pile.

## Contents

- [How to install and launch](#how-to-install-and-launch)
- [How to use it](#how-to-use-it)
- [What it does](#what-it-does)
- [Meet the pets](#meet-the-pets)
- [Fireplaces](#fireplaces)
- [macOS and Windows differences](#macos-and-windows-differences)
- [Building from source](#building)
- [Performance](#performance)
- [Project layout](#project-layout)
- [Releasing](#releasing)

## How to install and launch

SnowyCat is free and made for fun. It isn't sold through the App Store or Microsoft Store, so the first launch needs one extra click on both systems. That's normal for small independent apps.

### macOS

Needs macOS 13 Ventura or later; Apple Silicon and Intel.

1. Download **[SnowyCat-macOS.dmg](https://github.com/VicChorn/SnowyCat/releases/latest/download/SnowyCat-macOS.dmg)** and open it.
2. Drag **SnowyCat** onto **Applications**.
3. Open SnowyCat from Applications or Launchpad.
4. **First launch only:** macOS says it can't check the app for malicious software. Click **Done**.
   - Then open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to SnowyCat. Confirm with your password or Touch ID.
   - From then on it opens normally.
   - <sub>If you're comfortable with Terminal, this does the same thing: `xattr -dr com.apple.quarantine /Applications/SnowyCat.app`</sub>

A snowflake appears in the menu bar at the top right. There's no Dock icon. Settings opens by itself the first time.

**To remove it:** choose **Quit SnowyCat** from the snowflake menu, then drag SnowyCat from Applications to the Bin.

### Windows

Needs Windows 10 or 11. There's nothing to install.

1. Download **[SnowyCat-Windows.zip](https://github.com/VicChorn/SnowyCat/releases/latest/download/SnowyCat-Windows.zip)**.
2. Right-click it → **Extract All…**, then move the **SnowyCat** folder somewhere it can stay (for example Documents).
3. Double-click **SnowyCat.exe**.
4. **First launch only:** if Windows says "Windows protected your PC", click **More info → Run anyway**.

A snowflake appears by the clock. If you can't see it, click the small **^** arrow next to the clock. The zip includes a plain-text `Read me.txt` with the same steps.

**To remove it:** right-click the snowflake → **Quit SnowyCat**, then delete the folder. Settings are kept in `%APPDATA%\SnowyCat`; delete that folder too if you want.

> **Windows version: beta.** It's a fresh port of the Mac app. If something looks wrong, please [open an issue](https://github.com/VicChorn/SnowyCat/issues).

## How to use it

| | macOS | Windows |
|---|---|---|
| Open Settings | Snowflake in the menu bar → **Settings…** | **Click** the snowflake by the clock |
| Quick menu | **Click** the snowflake in the menu bar | **Right-click** the snowflake |
| Start at login | Settings → General | Settings → General |

**Out of the box:**
- **On a Mac,** everything is switched on: snow, the fireplace and all four pets.
- **On Windows,** only gentle snow is on. Turn on the fireplace and the pets in Settings, or from the quick menu.

**Things to try:**
- **Shake a window** by its title bar: its snow falls off.
- **Close a window** that has snow on it and watch the snow tumble down.
- **Play with a pet:** stroke it with the mouse (it purrs), click it (it mews, woofs or goes "hrrm!"), drag it up and let go.
- **Drag the fireplace** anywhere; right-click it to change its style or mute it.
- **Use the quick menu** for *Bury my desktop* (a 25-second blizzard) and *Shake it all off*.
- **Change the look** in Settings: amount of snow, flake size, wind, snow depth, pet size, sound volumes and smoothness.

## What it does

- **Falling snow** in two depth layers, with adjustable amount, flake size and wind.
- **Snow piles up on top of every app window** and moves with it. Shake a window to knock the snow off. Close a window and its snow tumbles down onto the drift. Switching, hiding or minimising windows keeps their snow.
- **A snowdrift** along the bottom of each screen (on Windows, on top of the taskbar).
- **A pixel-art fireplace** with flickering fire, a warm glow and a synthesised crackle. Drag it anywhere; right-click for style, mute, "keep in front" and hide.
- **Four pixel pets** with their own animations, tricks, voices and scenes together (below).
- **Play buttons:** *Bury my desktop* (a 25-second blizzard) and *Shake it all off*.
- **Stays out of the way:** hides in full-screen apps, and stops completely when the screen is locked or asleep.
- **Snow-free screenshots.**
  - **macOS:** pressing a screenshot shortcut hides everything for a moment. Defaults are Shottr's ⇧⌘1 and ⌃\\ plus ⇧⌘3/4/5, editable in Settings → General. This needs Accessibility access. Separately, the app can be hidden from all screen capture.
  - **Windows:** SnowyCat is hidden from screenshots and screen sharing by default.
- **Smoothness** setting (20, 30 or 60 fps), sound volumes, sizes, and opening at login.

## Meet the pets

<p align="center"><img src="docs/media/pets.gif" alt="The four pets sitting, purring, doing tricks and napping" width="900"></p>

| | macOS name | Windows name | Personality |
|---|---|---|---|
| Black cat (she) | **Lana** | **Mochi** | Slim, warm brown eyes. Big stretches and sudden zoomies. |
| Brown tabby (he) | **Tory** | **Waffles** | Bigger and rounder. Never far from his ball of yarn: crouch, wiggle, swat, chase. |
| Corgi (he) | **Biscuit** | **Noodle** | Big ears, white socks, fluffy bottom. Sploots, rolls over, play-bows, woofs. |
| Bear (he) | **Mishytka** | **Mishytka** | A round teddy bear in a striped scarf. Honey, waving, snowflake catching, bear hugs. |

Everyone sits, blinks, wanders, naps (by the fireplace when it's on), purrs with hearts when you stroke them with the cursor, makes a sound and hops when clicked, and can be picked up and dropped. Their voices are synthesised: mews and purrs, woofs and panting, and Mishytka's little "hrrm-hm!" and contented hum.

### Mishytka

<p align="center"><img src="docs/media/mishytka.gif" alt="Mishytka waving, eating honey, catching snowflakes, rolling over and napping" width="520"></p>

### Playing together

Every few minutes, pets who are free and on the same screen meet up:

<p align="center"><img src="docs/media/friends.gif" alt="Bear hug, sharing honey, catching snowflakes together and a cuddle nap" width="760"></p>

- **Any two:** a snuggle nap (nose boop, then napping side by side) or a chase (an invitation, then a dash).
- **Corgi and a friend:** a greeting (bow and woof, the friend answers back).
- **The two cats:** the black cat sneaks up and nibbles the tabby's bottom (he jumps, she bolts, he follows), or chews his ear while he naps.
- **Mishytka and a friend:** a **bear hug**, **sharing his honey** (he holds out the pot, the friend licks it), **catching snowflakes** together, and a **cuddle nap** with a friend on each side.
- **Three or more:** a parade (led by the corgi, or by Mishytka when the corgi is away), or a pile-up nap.

Grab, click or stroke a pet mid-scene and it simply goes back to its own life. Settings → Pets → *Play together now!* starts a scene straight away.

## Fireplaces

<p align="center"><img src="docs/media/fireplaces.gif" alt="Red brick, stone cottage and iron stove fireplaces" width="760"></p>

## macOS and Windows differences

The two versions share the same art, behaviour and sound design. The art is drawn in code, and the Windows version is a line-by-line port of the Swift drawing code, so both draw identical sprites. Defaults differ on purpose:

| | macOS | Windows |
|---|---|---|
| Pet names | Lana, Tory, Biscuit, Mishytka | Mochi, Waffles, Noodle, Mishytka |
| On by default | Snow, fireplace, all pets | Snow only |
| Default snow amount | 0.45 | 0.2 |
| Hidden from screen capture | Off (the screenshot-shortcut trick is on) | On |
| Version | `Resources/Info.plist` | `windows/SnowyCat.Windows.csproj` |

## Building

### macOS

Needs only the free Xcode Command Line Tools (`xcode-select --install`): no full Xcode and no Apple Developer account.

```sh
./scripts/build.sh      # → build/SnowyCat.app (universal: Apple Silicon + Intel)
./scripts/make_dmg.sh   # → build/SnowyCat-<version>.dmg
./scripts/make_icns.sh  # regenerates the app icon (only if you change it)
```

The app is signed ad hoc, which is fine for running locally and sharing with friends.

Debug flags: launch the binary with `--scenes` to run pet scenes back to back and print what happens. Add `--scene=<name>` to run just one kind. Names: `snuggle`, `chase`, `greet`, `buttNibble`, `earNibble`, `parade`, `pileNap`, `bearHug`, `honeyShare`, `snowCatch`, `bearNap`. `--settings` opens Settings on launch.

### Windows

Builds on macOS, Linux or Windows with the [.NET SDK](https://dotnet.microsoft.com/download) (8 or later). The output targets .NET Framework 4.8, so it runs on a stock Windows 10/11 PC.

```sh
cd windows
./build.sh              # → build/SnowyCat-Windows-<version>.zip
```

`windows/tools/make_icon.py` regenerates `SnowyCat.ico` (pure Python, no packages needed).

### README animations

```sh
./scripts/make_media.sh                 # → docs/media/*.gif, snow-desktop.mp4, hero.png, wallpaper.png, icon.png
./scripts/make_media.sh --desktop-only  # just the snow-only desktop demo
```

The GIFs are rendered from the app's own pixel-art code on a plain winter background, not recorded from a screen. The snow-only demo (`scripts/media/Desktop.swift`) draws a generic desktop over an illustrated Swiss village wallpaper, using the same snow-cap and drift shapes as the app. Re-run this after changing the art and they stay in sync.

## Performance

SnowyCat is built to be light. On macOS:

- **Falling snow is drawn by a small Metal shader.** Each flake's position is a formula of time computed on the GPU, so the CPU does no per-flake work. Drawing stops completely when no snow is falling.
- **Snow on windows and the drift** are Core Animation shapes, redrawn only when a window moves (otherwise every 1–2 seconds).
- **The window tracker adapts:** 30 checks per second only while something moves, otherwise 5 per second, and 1 per second when paused.
- **Everything stops** when the screen is locked, the display sleeps, the screensaver runs or a full-screen app is in front.
- **Battery saver** (Settings → Smoothness) runs at 20 fps with half-resolution snow; Low Power Mode turns it on automatically.

Measured on an Apple Silicon Mac with a 2560×1440 display: about 4–5% CPU for the app plus 6–8% extra WindowServer load, using about 50 MB of memory.

On Windows, the snow is drawn on the CPU into one transparent layered window per monitor. The still parts (snow caps and drift) are kept in a separate layer and only redrawn where they change. The update rate also drops when nothing is moving. It has not been measured yet.

## Project layout

```
Sources/SnowyCat/        macOS app (Swift, AppKit + SwiftUI + Metal)
Resources/               Info.plist (version), app icon
scripts/                 build, DMG, icon and README-media scripts
windows/                 Windows port (C#, WinForms + Win32 layered windows, .NET Framework 4.8)
  src/                   one file per area, mirroring the Swift sources
  Read me.txt            end-user instructions shipped inside the zip
docs/media/              README images (generated by scripts/make_media.sh)
samples/                 early style exploration (pixel art vs vector)
```

| macOS | Windows | What it does |
|---|---|---|
| `OverlayController.swift` | `Overlay.cs` | Overlay windows per screen, adaptive update loop, sleep/lock handling |
| `WindowTracker.swift` | `WindowTracker.cs` | Reads window positions, keeps snow per window, detects shakes |
| `SnowRenderer.swift`, `ScreenSnow.swift` | `ScreenSnow.cs` | Falling snow, snow caps, the drift, bursts |
| `Settings.swift` | `Settings.cs` | All options with defaults; saved automatically |
| `SettingsView.swift` | `SettingsForm.cs` | Settings window |
| `AppDelegate.swift` | `Program.cs` | Menu bar / tray icon and menu |
| `ScreenshotGuard.swift` | (capture exclusion in `LayeredWindow.cs`) | Snow-free screenshots |
| `FireplaceArt.swift`, `Fireplace.swift`, `FireSound.swift` | `FireplaceArt.cs`, `Fireplace.cs`, `Audio.cs` | Pixel fireplaces, their window and glow, crackle |
| `PixelGrid.swift` | `PixelGrid.cs` | Tiny pixel canvas with shapes and outlines |
| `PetSpecies.swift`, `Corgi.swift`, `Bear.swift` | `PetSpecies.cs`, `Corgi.cs`, `Bear.cs` | Pets' pixel art and animation tables |
| `Pet.swift`, `PetSound.swift` | `Pet.cs`, `Audio.cs` | Pet behaviour and synthesised voices |
| `PetDirector.swift` | `PetDirector.cs` | Scenes between pets, written as step lists |

**To add a pet animation:**
1. Add a `PetAction` case.
2. Draw it in each species' `draw`.
3. Give it an entry in `animations`.
4. If it's a trick the pet chooses by itself, list it in `tricks` and handle it in `PetController.decideNext`.

Do the same in the C# files.

**To add an option:** add a field with a default value to `SnowConfig` (`Config` on Windows). Settings saved earlier keep working.

## Releasing

1. Bump the version in `Resources/Info.plist` (`CFBundleShortVersionString` and `CFBundleVersion`) and in `windows/SnowyCat.Windows.csproj` (`<Version>`).
2. Run `./scripts/make_dmg.sh` and `windows/build.sh`.
3. If the art changed, run `./scripts/make_media.sh`.
4. Add a section to [CHANGELOG.md](CHANGELOG.md).
5. Create a GitHub release tagged `v<version>`. Attach the builds under fixed names, so the download buttons always point at the newest version:
   - `build/SnowyCat-<version>.dmg` as **`SnowyCat-macOS.dmg`**;
   - `build/SnowyCat-Windows-<version>.zip` as **`SnowyCat-Windows.zip`**.
   Build outputs are not committed.

## Credits

Made with love for winter evenings by [VicChorn](https://github.com/VicChorn). Pixel art, sounds and the wallpaper are all drawn or synthesised in code. Released under the [MIT licence](LICENSE).
