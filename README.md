# obs-vp9-fix

Fix for **OBS Studio crashing when you stop a Custom FFmpeg WebM/VP9 recording** (transparent alpha recordings).

Tested on **OBS 32.1.2**, Windows 11, `Transparent` profile (`libvpx-vp9` + RGB).

## What's the bug?

You hit Stop Recording → video saves fine → OBS crashes ~1s later in `avcodec-61.dll`.

Root cause: race condition in `obs-ffmpeg.dll` — stop tears down the encoder while the video thread is still encoding a frame.

## What's the fix?

Patch `plugins/obs-ffmpeg/obs-ffmpeg-output.c` (+ `.h`):

- `encode_mutex` — stop waits for in-flight encodes before freeing memory
- VP9 flush on encoder close
- shutdown flags set before teardown

See [docs/simple-guide.md](docs/simple-guide.md) for the explain-like-I'm-five version.

## Quick install (Windows)

**Requirements:** OBS 32.1.2 installed, [Visual Studio 2022](https://visualstudio.microsoft.com/), [CMake](https://cmake.org/), [Git](https://git-scm.com/), PowerShell as **Administrator**.

```powershell
git clone git@github.com:hockyy/obs-vp9-fix.git
cd obs-vp9-fix

# 1. Close OBS, then build patched obs-ffmpeg.dll (~5-15 min first run, downloads deps)
powershell -ExecutionPolicy Bypass -File .\scripts\build.ps1

# 2. Install into OBS (backs up original to obs-ffmpeg.dll.bak)
powershell -ExecutionPolicy Bypass -File .\scripts\install.ps1
```

Reopen OBS. Record → Stop with your WebM/VP9 profile. Should not crash.

## Manual patch apply

If you already have an OBS source tree:

```bash
git clone --depth 1 --branch 32.1.2 https://github.com/obsproject/obs-studio.git
cd obs-studio
git submodule update --init --depth 1 plugins/obs-browser plugins/obs-websocket
git submodule update --init --depth 1 deps/libdshowcapture/src
git apply ../patches/obs-ffmpeg-stop-crash.patch
# then build obs-ffmpeg target (see scripts/build.ps1)
```

## Re-install after OBS update

OBS updates overwrite `obs-ffmpeg.dll`. Re-run `build.ps1` + `install.ps1` (try matching patch to your OBS tag).

## Revert

```powershell
# Close OBS first
Copy-Item "C:\Program Files\obs-studio\obs-plugins\64bit\obs-ffmpeg.dll.bak" `
          "C:\Program Files\obs-studio\obs-plugins\64bit\obs-ffmpeg.dll" -Force
```

## Related upstream issues

- [obsproject/obs-studio#10178](https://github.com/obsproject/obs-studio/issues/10178) — stop crash with libvpx-vp9
- [obsproject/obs-studio#7536](https://github.com/obsproject/obs-studio/issues/7536) — same class of bug on Linux

PRs welcome if you want this merged upstream.

## Docs

| File | Description |
|------|-------------|
| [docs/simple-guide.md](docs/simple-guide.md) | Easy explanation |
| [docs/technical-report.md](docs/technical-report.md) | Full technical write-up |

## License

GPL-2.0-or-later (same as OBS Studio). See [LICENSE](LICENSE).
