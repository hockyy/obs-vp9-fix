# OBS Studio VP9/WebM Stop-Crash Fix Report

> **Easy version:** see [docs/simple-guide.md](./docs/simple-guide.md)  
> **Repo:** https://github.com/hockyy/obs-vp9-fix  
> **Status:** FIXED — v2 patch verified working (2026-07-12)

**Date:** 2026-07-12  
**System:** Windows 11 25H2 (build 26200), OBS Studio 32.1.2 (64-bit)  
**Profile:** `Transparent` — Custom FFmpeg output, WebM + `libvpx-vp9` + alpha (RGB)  
**CPU:** Intel Core Ultra 7 265K · **GPU:** NVIDIA RTX 4070 Ti SUPER  

---

## Executive Summary

After stopping a transparent WebM recording, OBS crashed with access violation `c0000005` in `avcodec-61.dll`. The recorded file was saved correctly; the crash occurred during encoder teardown (~1 second after stop).

The failure is a **thread-safety race** in OBS’s Custom FFmpeg output plugin (`obs-ffmpeg.dll`): the main thread frees FFmpeg encoder state while the video I/O thread may still be inside `receive_video()`.

**v1 patch** (guard flags only) was insufficient — crash persisted with `receive_video+0x290`.

**v2 patch (working):** added `encode_mutex` so shutdown waits for in-flight encodes, plus VP9 encoder flush in `close_video()`. Installed DLL size: **266,240 bytes**.

Also applied OBS profile/config hardening (replay buffer off, Vertical Canvas backtrack off, VP9 custom flags).

---

## Symptoms

| Item | Detail |
|------|--------|
| **When** | Immediately after pressing Stop Recording |
| **Error** | `Unhandled exception: c0000005` (access violation) |
| **Fault module** | `avcodec-61.dll` (FFmpeg, bundled with OBS) |
| **Crashed thread** | `video-io: video thread` |
| **Recording output** | Saved successfully to `C:\Users\miki\Videos\*.webm` |
| **Frequency** | Reproducible — 3 crashes on 2026-07-12 within ~13 minutes |

### Example crash stack (2026-07-12 02:14:26)

```
avcodec-61.dll
  └─ obs-ffmpeg.dll!receive_video+0x250
       └─ obs.dll!default_raw_video_callback+0x70
            └─ obs.dll!video_thread+0x25e
```

### Example OBS log timeline (session `2026-07-12 02-12-29.txt`)

```
02:14:05  ==== Recording Start ====   (adv_ffmpeg_output)
02:14:24  Output 'adv_ffmpeg_output': stopping  (588 frames)
02:14:24  ==== Recording Stop =====
02:14:25  OBS crash
```

The file `2026-07-12 02-14-05.webm` (125 MB) was written with a last-modified time matching the stop event.

---

## Environment & Recording Setup

### Transparent profile (Advanced → Recording → FFmpeg)

| Setting | Value |
|---------|-------|
| Container | WebM |
| Video encoder | `libvpx-vp9` (software VP9) |
| Audio encoder | `libopus` |
| Color format | RGB (alpha/transparency) |
| Resolution | 1920×1080 @ 30 fps |
| Output path | `C:\Users\miki\Videos` |
| Bitrate | 10000 kbps video / 128 kbps audio |

### Contributing config issues (fixed separately)

- **Replay buffer enabled** (`RecRB=true`) alongside Custom FFmpeg recording
- **Vertical Canvas backtrack enabled** — logged on every record start:
  ```
  [Vertical Canvas] error starting backtrack: custom ffmpeg
  ```
- **HAGS enabled** on NVIDIA GPU (known OBS stability risk, not patched here)
- Heavy third-party plugin load (ATK audio, Vertical Canvas, etc.)

---

## Root Cause Analysis

### The race

On stop, OBS calls `ffmpeg_output_stop()` → `ffmpeg_output_full_stop()` → `obs_output_end_data_capture()` + `ffmpeg_deactivate()`.

`ffmpeg_deactivate()` eventually calls `ffmpeg_data_free()`, which closes the VP9 codec context and frees AVFrames.

Meanwhile, the **video thread** can still invoke the raw video callback `receive_video()`, which reads `output->ff_data` and calls:

- `av_frame_make_writable(data->vframe)`
- `avcodec_send_frame(context, data->vframe)`
- `avcodec_receive_packet(context, packet)`

If `ffmpeg_data_free()` runs first, `receive_video()` touches freed memory → crash in `avcodec-61.dll`.

### Why the video file survives

OBS streams encoded packets to disk during recording. By the time Stop is pressed:

1. All frames are encoded and muxed
2. OBS logs `==== Recording Stop ====`
3. Crash happens during **post-stop cleanup**, not during file write

WebM/MKV containers often remain playable even if finalization is interrupted, but in these cases the stop completed cleanly before the crash.

### Why VP9 + Custom FFmpeg is especially affected

Software VP9 encoding via Custom FFmpeg Output is a slow, fragile path. OBS maintainers treat it as largely **unsupported / use-at-your-own-risk**. The shutdown race is easier to hit when the encoder thread is still draining frames as the main thread tears down state.

---

## Related GitHub Issues & PRs

These upstream threads describe the same class of bug (not identical patches, but same subsystem and symptoms):

| Reference | Title | Relevance |
|-----------|-------|-----------|
| [obsproject/obs-studio#10178](https://github.com/obsproject/obs-studio/issues/10178) | `[reproducible freeze] on stop recording with obs-ffmpeg-output` | **Primary match.** Reporter documented main thread freeing `ffmpeg_data` while video thread still accesses it. Reproducible with **`libvpx-vp9`**; maintainers closed as Custom FFmpeg being unsupported but invited a PR if a fix is found. |
| [obsproject/obs-studio#7536](https://github.com/obsproject/obs-studio/issues/7536) | `OBS crashes on linux when I stop screen recording to mkv + libvpx` | Same `receive_video` / `ffmpeg_data_free` race on stop; backtrace through `close_video` → `vpx_free`. |
| [obsproject/obs-studio#7591](https://github.com/obsproject/obs-studio/issues/7591) | `OBS crashes on linux when I stop screen recording to mkv + libtheora` | Same pattern in Custom FFmpeg output teardown. |
| [obsproject/obs-studio#4022](https://github.com/obsproject/obs-studio/issues/4022) | `OBS Crash streaming to ICECAST via webM format` | VP9/WebM via Custom FFmpeg; libvpx compatibility issues. |
| [obsproject/obs-studio#9900](https://github.com/obsproject/obs-studio/pull/9900) | `obs-ffmpeg: Initialize stopping member variable to false` | Related **`stopping` flag** lifecycle fix (different bug: stale `stopping=true` on restart), merged to master. Shows OBS has had ongoing `stopping` state bugs in this module. |

### Upstream status

As of OBS **32.1.2**, `receive_video()` in `plugins/obs-ffmpeg/obs-ffmpeg-output.c` **does not** check `output->active` or `stopping(output)` before touching encoder state. There is **no merged PR** specifically fixing this VP9 stop-crash race at the time of this report.

Our patch implements the fix OBS devs suggested contributors could provide in [#10178](https://github.com/obsproject/obs-studio/issues/10178).

---

## The Fix

### 1. Source patch (v2 — working)

Applied against OBS **32.1.2** tag (`plugins/obs-ffmpeg/obs-ffmpeg-output.c` + `.h`):

**A. `encode_mutex` — the fix that actually worked**

- `receive_video()` / `receive_audio()` lock `encode_mutex` for the entire encode
- `ffmpeg_deactivate()` locks `encode_mutex` before `ffmpeg_data_free()`
- Stop thread **waits** until any in-flight frame finishes — no more use-after-free

**B. Guard checks (v1, kept but not sufficient alone)**

```c
pthread_mutex_lock(&output->encode_mutex);
if (!output->active || stopping(output))
    goto unlock;
if (!data->video || !data->initialized)
    goto unlock;
// ... encode ...
unlock:
    pthread_mutex_unlock(&output->encode_mutex);
```

**C. Shutdown ordering in `ffmpeg_output_full_stop()`**

```c
if (output->active) {
    os_atomic_set_bool(&output->stopping, true);
    output->active = false;
    obs_output_end_data_capture(output->output);
    ffmpeg_deactivate(output);  // blocks on encode_mutex
}
```

**D. VP9 flush in `close_video()`**

Send `NULL` frame to encoder and drain remaining packets before `avcodec_free_context()`.

**E. v1-only changes (insufficient)**

Guard flags without mutex still allowed a frame mid-encode during teardown. OBS log showed: `warning: 1 frames left in the queue on closing`.

### 2. Build

| Item | Value |
|------|-------|
| Source | `obs-studio/` (clone of tag `32.1.2` with patch applied) |
| Build script | `install-patched-obs-ffmpeg.ps1` |
| CMake | 4.4.0 (installed via winget) |
| Generator | Visual Studio 2022, x64 |
| Target | `obs-ffmpeg` (Release) |
| Output artifact | `obs-ffmpeg-patched.dll` (266,240 bytes — v2) |

Build flags used:

```powershell
cmake -S obs-studio -B obs-studio/build -G "Visual Studio 17 2022" -A x64 `
  -DENABLE_UI=OFF -DENABLE_SCRIPTING=OFF -DENABLE_BROWSER=OFF
cmake --build obs-studio/build --config Release --target obs-ffmpeg --parallel
```

### 3. Install location

OBS loads the plugin from:

```
C:\Program Files\obs-studio\obs-plugins\64bit\obs-ffmpeg.dll
```

**Not** `bin\64bit\` (common mistake).

Install script (requires OBS closed, run as Administrator):

```powershell
powershell -ExecutionPolicy Bypass -File "apply-obs-fix.ps1"
```

This backs up the original to `obs-ffmpeg.dll.bak` and copies `obs-ffmpeg-patched.dll` into place.

### 4. OBS profile / plugin config changes

Applied to reduce conflicting outputs and stabilize VP9 encoding:

**`%AppData%\obs-studio\basic\profiles\Transparent\basic.ini`**

| Setting | Before | After |
|---------|--------|-------|
| `RecRB` | `true` | `false` |
| `FFVCustom` | *(empty)* | `-pix_fmt yuva420p -auto-alt-ref 0 -lag-in-frames 0 -deadline realtime -cpu-used 8` |

**`%AppData%\obs-studio\plugin_config\vertical-canvas\config.json`**

| Setting | Before | After |
|---------|--------|-------|
| `backtrack` | `true` | `false` |

---

## Files in This Workspace

| File | Purpose |
|------|---------|
| `OBS-Crash-Fix-Simple-Guide.md` | Plain-English guide (start here) |
| `obs-ffmpeg-stop-crash.patch` | Unified diff for upstream submission (v1; v2 adds mutex in source) |
| `obs-studio/` | Patched OBS 32.1.2 source tree |
| `obs-ffmpeg-patched.dll` | Built, ready-to-install plugin |
| `install-patched-obs-ffmpeg.ps1` | Full rebuild + install script |
| `apply-obs-fix.ps1` | Quick install (OBS must be closed) |
| `Crash 2026-07-12 02-14-26.txt` | Original crash log |
| `OBS-VP9-Stop-Crash-Fix-Report.md` | This report |

---

## Verification Checklist

After installing the patched DLL:

1. Close and reopen OBS (required to load new plugin)
2. Select **Transparent** profile
3. Record 10–20 seconds of transparent WebM (same scene as before)
4. Press **Stop Recording**
5. Confirm:
   - [ ] OBS does **not** crash
   - [ ] `.webm` file appears in `C:\Users\miki\Videos`
   - [ ] File plays with alpha intact
6. Repeat start/stop 3–5 times rapidly (this previously crashed within 1–2 cycles)

---

## Revert Instructions

If anything regresses, restore the original plugin:

```powershell
# Close OBS first
Copy-Item "C:\Program Files\obs-studio\obs-plugins\64bit\obs-ffmpeg.dll.bak" `
          "C:\Program Files\obs-studio\obs-plugins\64bit\obs-ffmpeg.dll" -Force
```

To restore profile settings, revert `basic.ini` from `basic.ini.bak` if one exists, or set `RecRB=true` and clear `FFVCustom`.

---

## Recommended Upstream Contribution

This patch is a good candidate for an OBS PR:

- **Target file:** `plugins/obs-ffmpeg/obs-ffmpeg-output.c`
- **Reference issues:** #10178, #7536
- **Test plan:** Custom FFmpeg Output → WebM → `libvpx-vp9`; start/stop recording repeatedly with an active video source; verify no crash on Windows and Linux
- **Risk:** Low — adds early returns on an already-stopping output; sets `active=false` before free, which is the correct ownership boundary

Suggested PR title:

> obs-ffmpeg: guard receive_video/receive_audio during output shutdown

---

## Optional Further Hardening (not applied)

| Item | Notes |
|------|-------|
| Disable HAGS | Windows → Graphics → turn off Hardware-accelerated GPU scheduling; reboot |
| Update NVIDIA driver | Currently 32.0.16.1062 |
| Reduce plugin load | Test in OBS Safe Mode if issues persist |
| Alternative encoder | NVENC for non-alpha recordings; reserve VP9 WebM for transparency-only takes |

---

## Summary

| Question | Answer |
|----------|--------|
| **Was the recording corrupted?** | No — crash was post-stop cleanup |
| **What broke?** | Race in `obs-ffmpeg.dll` during VP9 encoder teardown |
| **Is this an OBS bug?** | Yes — acknowledged pattern, no official fix in 32.1.2 |
| **What we shipped** | Patched `obs-ffmpeg.dll` + profile/config hardening |
| **Install pending?** | No — v2 installed and verified working |

---

*Report generated from crash analysis session on 2026-07-12. OBS version 32.1.2, libobs 32.1.2.*
