# Changelog

## 0.8.1 (2026-12-23)

- **Fixed: lights could pile up into a solid wall of bulbs.** With "Hanging swags" and the width slider at "Narrow", hundreds of lights were drawn on top of each other. Every look now has its own sensible slider range, and there is always a gap between the lights. Settings outside the new ranges are corrected when SnowyCat starts.
- Windows: the Lights page only shows the sliders that do something for the look you picked.

## 0.8.0 (2026-12-23)

- **New: Christmas tree.**
  - A pixel tree with twinkling lights that chase round it, a glowing star, a garland and baubles.
  - Snow settles on its branches while it snows. Drag it quickly left and right to shake it off; "Shake it all off" clears it too.
  - Two styles (classic, frosted fir), a size setting and "keep in front of windows".
  - Pets sometimes nap under it.
  - On by default on the Mac, off on Windows.
- **New: Christmas lights on windows** (on by default, own tab in Settings).
  - Seven kinds in fine pixels: round bulbs, baubles, classic bulbs, slim bulbs, fairy lights, little stars, icicles. Glow and a dark outline can be switched on and off.
  - They stand in the snow on top of the window, so nothing inside it is covered: tiny bulbs tucked in the snow, warm pinpricks, or a sprig of fir in the corner. They rise and sink with the snow.
  - Or hanging along the edge: a tight row, resting on top, swags, or swags and sides.
  - Only on the window you're using: when you switch, they fade out on one and in on the other. Can be switched to all windows.
  - One string for the whole screen, in the snow along the bottom (off by default).
  - They fade away while the pointer is on them. Twinkling, running along, taking turns or always on.
  - Sliders for the space between lights, the width and depth of the swags, the number of lights and their size.
  - They swing when you drag a window, and clicks go straight through them.
- **New: snow breaks off in chunks** when you shake a window: slabs crack off, tumble and burst below. Or choose a crumbling curtain, or the old soft clumps (Settings → Snow). Only as much falls as was lying there: a dusting gives a few crumbs, not a whole avalanche.
- **New: snow you can see on white windows.** Settled snow has a soft halo; or choose a shadow, an outline, both or nothing, and a tint (ice blue, lavender, cool grey, frosty mint).
- **New: falling flakes are fine powder**, flat little specks. Or choose specks with pixel snowflakes among them, or the round flakes from before: plain, outlined or with a shadow. A slider sets how well they show on white (Settings → Snow).
- **New: pets play with the pointer.** Bring the pointer down near them and now and then one chases it and pounces (one pet at a time, with a few minutes' rest in between):
  - the cats swat at it;
  - the corgi play-bows;
  - the bear goes "rawr".

  Keep it still and they curl up beside it. On by default; switch it off in Settings → Pets.
- **New: gently push windows** (off by default). Now and then a pet stands up, leans on a window near the bottom of the screen with both paws and pushes it 10–20 points in four smooth shoves. It stops the moment you touch the mouse or keyboard. On a Mac this needs Accessibility access, asked for only when you switch it on.
- **New: climbing onto windows** (demo, off by default):
  - pets jump up onto low windows (within about three times their height) and walk along the top;
  - they ride along when you move the window, and fall off if it closes or gets covered;
  - you can drop a pet onto a window;
  - they don't climb "always on top" or maximized windows.
- **New: more ways to enjoy being stroked.** Pets switch between several as you go: cats purr, knead, lean into your hand and roll belly-up; the corgi wiggles, tilts his head and rolls over; the bear sways, holds his cheeks, rolls and waves.
- **New: they follow you after a stroke.** When you stop petting and move away, a pet often trots after the pointer for 3–5 seconds.
- **Snow builds up gradually**: first scattered specks, then patches, a thin layer and finally mounds, to the same full height as before. It starts from nothing at launch, and the tree has 16 snow stages instead of 4.
- The snow along the bottom is lower by default (20 points, was 34) and, on a Mac, lies behind the Dock instead of covering it. The two snow height sliders in Settings now go much lower. If you never moved the bottom slider from 34, it changes to 20 too.
- Snow now stays glued to a window while you drag it, instead of trailing behind.
- **New: paws on the screen.** Every pet sometimes stands up on its back legs and pats the inside of your screen.
- Stroking is easier: a pet holds still when the pointer is on it, and small slips off its edge no longer reset it.
- Fixed (macOS): snow piled on a window no longer shows through notifications and other system pop-ups.
- Snow on a window right under the menu bar still lies over the bar (macOS).
- Closing Settings now frees its window and stops its animated previews (macOS).
- Full-screen videos are recognised even when the browser has a small window of its own in front (it kept snowing over them).
- Fixed (macOS): each display change (sleep, resolution, monitors) could leave an old full-screen snow window in memory.
- Low Power Mode no longer drops the snow to 20 fps and half resolution, which made it look jerky; it only turns 60 fps into 30 (macOS).
- Lighter on the system (macOS): window checks slow down while you're away from the mouse and keyboard, and settled snow is worked out once a second and redrawn only when it has visibly changed (both systems).
- On a Mac only Lana and Tory are switched on by default now. On Windows all pets still start off.
- New default snow on both systems: lots of tiny, fine flakes that pile up quickly. Settings you've already chosen are kept.
- Debug flags `--pets-debug` and `--pointer-demo`; on a Mac also `--stroke-demo` and `--push-demo=<pid>`.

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
