# macOS app (experimental)

`build-app.sh` packages the official Windows release as `FF6 HD-2D.app` for Apple Silicon Macs. It doesn't need the engine source, and it doesn't modify `ff6hd.exe`.

## Build

You need an Apple Silicon Mac with macOS 26 or later, Rosetta, and Xcode or its command line tools.

```sh
macos/build-app.sh ~/Applications
```

Downloads are pinned by SHA-256, except the conda-forge build tools, which are pinned by version. Everything is kept in a temporary folder and nothing is installed system-wide. The app is about 1 GB. You still need your own ROM.

## How it works

The player needs OpenGL 4.5 and macOS stops at 4.1, so the app supplies its own graphics stack:

`ff6hd.exe` → Wine → Mesa Zink (OpenGL on Vulkan) → Mesa KosmicKrisp (Vulkan on Metal)

MoltenVK can't take KosmicKrisp's place here, because Zink requires `nullDescriptor` and MoltenVK 1.4.2 doesn't provide it. The script builds KosmicKrisp for x86-64 because Wine runs under Rosetta.

## Shader cache

Stock Mesa turns its shader cache off on Windows, so it reports no program binary formats. The player then can't save its programs and compiles all 274 in-process at every launch. `mesa-windows-shader-cache.patch` adds a small file-based cache backend for Windows, and the script builds Mesa's OpenGL driver with it.

Time until the player logged `programs ready`, one run each on an M5 Max:

| Launch | Stock Mesa | Patched |
| --- | --- | --- |
| First, with an empty macOS Metal shader cache | 486 s | 298 s |
| Metal cache filled, nothing saved by the player | 64 s | 50 s |
| Repeat launch with saved programs | Not possible | 25 s |

`FF6HD_SOFTWARE=1` uses the stock Mesa build, because the patched one leaves out the CPU renderer.

## Updates

At launch, the app checks this repository's latest release. If it's new, the app offers to install it, verifies GitHub's SHA-256 digest and backs up `saves` and `states` first. If anything fails, the installed version starts as usual. The updater looks for a release asset named `*windows*x86_64*.zip`.

## Files and settings

Data is in `~/Library/Application Support/FF6-HD2D`. The log is `last-run.log`.

| Variable | Effect |
| --- | --- |
| `FF6HD_SOFTWARE=1` | Use the slow CPU renderer, to check whether a problem comes from the GPU driver |
| `FF6HD_UPDATE=no` | Don't check for updates |
| `FF6HD_DATA=/path` | Use another data folder |

## Known limits

- The first launch can take about 5 minutes while shaders compile, or longer on a slower or busy Mac.
- The launcher sets `MESA_GL_VERSION_OVERRIDE=4.5`. The driver stack doesn't advertise 4.5 by itself, so some effects could draw incorrectly.
- Zink warns that `EXT_custom_border_color` is missing.
- Apple is phasing out Rosetta, so this may stop working after macOS 27.
- The app isn't signed or notarized.
- Updates replace only the game, not Wine or the graphics driver.
