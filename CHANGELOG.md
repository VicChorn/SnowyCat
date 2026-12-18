# Changelog

## 0.7.2 (2026-12-18), Windows

- Fixed: the mouse pointer could turn into a resize arrow when hovering over a pet (or the fireplace), usually right after switching a pet on in Settings. SnowyCat's windows now always show the normal arrow.

## 0.7.1 (2026-12-18), Windows

- Fixed: in Settings → Pets, long descriptions covered the "Show …" checkbox (only Waffles' was visible) and were cut off. Pet cards and the header now size themselves to the text, so larger fonts and display scaling fit.
- Pronouns now read "she" / "he" instead of symbols that Windows drew as small emoji boxes.

## 0.7.0 (2026-12-18)

- **New pet: Mishytka**, a round little teddy bear in a striped scarf (macOS and Windows).
  - On his own: eats honey from his pot, waves, catches snowflakes on his tongue, rolls on his back and naps on his tummy. Goes "hrrm-hm!" when clicked and hums when stroked.
  - With friends: bear hug, sharing honey, catching snowflakes together and a cuddle nap. He also joins the parade (and leads it when the corgi is away), and gets greeted and chased.
- Mishytka has his own switch in Settings and in the menu. On macOS he's on by default; on Windows, like all pets, he's off by default.
- README animations are now rendered from the app's own art (`scripts/make_media.sh`), including a snow-only desktop demo with a Swiss village wallpaper.

## 0.6.0 (2026-12-18), Windows

- First Windows version, a port of the macOS app: snow on windows and the taskbar, fireplace, pets, scenes and sounds.
- Windows-only pet names: Mochi, Waffles and Noodle.
- Windows defaults: only snow on, at a lower amount (0.2); hidden from screenshots and screen sharing.
- Portable: a single `.exe` in a zip, no installer.

## 0.5.2 (2026-12-12), macOS

- First shared macOS version:
  - falling snow, snow piling up on windows and a ground drift;
  - three pixel-art fireplaces with a crackle;
  - Lana, Tory and Biscuit with their scenes together;
  - snow-free screenshots via screenshot shortcuts;
  - the fireplace can be kept in front of windows.
