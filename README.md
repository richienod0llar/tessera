# Tessera

Tessera keeps your Mac's windows neatly arranged, so you never drag or resize them by hand.

Open an app and Tessera fits its window next to the others; close one and the rest fill the gap. Choose how many windows share each screen (1 to 6) and how they're arranged: in a grid, side by side, stacked, or one big window with the rest beside it. Everything is a keyboard shortcut away, and it all runs quietly from the menu bar.

- **Automatic:** new windows tile themselves, with no setup.
- **Flexible:** four layouts, 1–6 windows per screen, and settings saved separately for each monitor.
- **Keyboard first:** swap, resize, focus and change layouts without touching the mouse.
- **Lightweight:** a small native app with no Dock icon and no dependencies.

## Requirements

- macOS 14 (Sonoma) or later
- Xcode or the Xcode Command Line Tools (Swift 5.9+), to build from source. To install the Command Line Tools, run:

  ```sh
  xcode-select --install
  ```

## Install from GitHub

1. **Clone the repository**

   ```sh
   git clone https://github.com/richienod0llar/tessera.git
   cd tessera
   ```

2. **Build the app**

   ```sh
   scripts/build.sh
   ```

   This creates `build/Tessera.app`.

3. **Move it to Applications**

   ```sh
   rm -rf /Applications/Tessera.app
   cp -R build/Tessera.app /Applications/
   open /Applications/Tessera.app
   ```

4. **Grant Accessibility access.** macOS asks for it on first launch. Click **Open System Settings** and turn on **Tessera** under Privacy & Security → Accessibility. Tiling starts right away, with no relaunch needed.

On first launch Tessera also:

- shows a **shortcut guide**. Reopen it any time from the menu bar: *Shortcut guide…*
- turns on **Open at login**. Turn it off from the menu bar if you prefer.

Tessera has no Dock icon or main window. Look for the grid icon in the menu bar.

## Updating

```sh
cd tessera
git pull
scripts/build.sh
pkill -x Tessera
rm -rf /Applications/Tessera.app
cp -R build/Tessera.app /Applications/
open /Applications/Tessera.app
```

### Accessibility stops working after an update

By default, the build script signs the app with an ad-hoc signature. That signature changes with every build, so macOS may treat each new build as a different app. If the Accessibility toggle is on but tiling doesn't start, reset the permission and grant it again:

```sh
tccutil reset Accessibility local.tessera
open /Applications/Tessera.app
```

To avoid this, sign with your own certificate so the permission survives rebuilds:

```sh
security find-identity -v -p codesigning   # copy the ID of your certificate
SIGN_ID=<certificate-id> scripts/build.sh
```

## Shortcuts

| Keys | Action |
|------|--------|
| `⌃⌥ ← → ↑ ↓` | Swap with the neighbouring window |
| `⌃⌥ ↩` | Make primary |
| `⌃⌥ ]` / `⌃⌥ [` | Next / previous window |
| `⌃⌥ =` / `⌃⌥ -` | Bigger / smaller |
| `⌃⌥ 0` | Reset sizes |
| `⌃⌥ F` | Float / tile the focused window |
| `⌃⌥ Z` | Focus mode (fill the screen) |
| `⌃⌥ R` | Retile |
| `⌃⌥ T` | Tiling on / off |
| `⌃⌥⇧ 1–4` | Grid / Columns / Rows / Side layout |
| `⌃⌥⌘ 1–6` | Number of windows on this screen |

You can also drag with the mouse: drop a window onto another to swap them, or drag a window's edge to resize the split.

## Uninstall

```sh
pkill -x Tessera
rm -rf /Applications/Tessera.app
tccutil reset Accessibility local.tessera
defaults delete local.tessera
```

Also remove Tessera from System Settings → General → Login Items if it's still listed there.

## Development

```sh
swift test             # run the layout tests
scripts/build.sh run   # build and launch
```

## License

Tessera is released under the [MIT License](LICENSE).
