# OBS Stop-Recording Crash — Simple Guide

**Status: FIXED (2026-07-12)**  
You record transparent WebM → press Stop → OBS used to explode. **It doesn't anymore.**

---

## TL;DR (read this if you're lazy)

| What happened | OBS crashed right after you stopped recording |
| What did *not* break | Your `.webm` file — it saved fine every time |
| Why | Two parts of OBS tried to use the video encoder at the same time when stopping |
| Fix | We replaced one small OBS file (`obs-ffmpeg.dll`) with a patched version |
| Do you need to do anything? | **No**, if it's already working. Just restart OBS after any future reinstall |

---

## What you saw (in normal words)

1. You hit **Start Recording** on your **Transparent** profile (WebM + VP9 + alpha).
2. You hit **Stop Recording**.
3. The video showed up in `C:\Users\miki\Videos` — **good**.
4. OBS immediately crashed — **bad**.

So the recording worked. OBS just died while "cleaning up" after the recording ended. Like saving a Word doc successfully then Word closing itself by slamming into a wall.

---

## Why it crashed (ELI5 version)

Think of OBS like a kitchen with **two workers**:

- **Worker A** (video thread) — still finishing the last frame of your recording
- **Worker B** (stop button) — throws away the blender the moment you hit Stop

Worker A reaches for the blender. Worker B already threw it in the trash. Worker A grabs garbage → **crash**.

That's literally what the crash log said: `avcodec-61.dll` + `obs-ffmpeg.dll!receive_video`.

Your video was already written to disk before the crash. The crash was **after** OBS logged `==== Recording Stop ====`.

---

## What we changed

### 1. Patched OBS plugin (the real fix)

We modified and rebuilt this file:

```
C:\Program Files\obs-studio\obs-plugins\64bit\obs-ffmpeg.dll
```

**Version 1** added "stop" flags. Still crashed — one frame could slip through.

**Version 2 (the one that worked)** added:
- A **lock** so Worker B waits until Worker A is done with the encoder
- A **flush** so VP9 finishes cleanly before shutdown

Backup of the original OBS file (if you ever need it):

```
C:\Program Files\obs-studio\obs-plugins\64bit\obs-ffmpeg.dll.bak
```

Working copy saved in this folder:

```
obs-ffmpeg-patched.dll
```

### 2. OBS settings tweaks (extra safety)

| What | Change | Why |
|------|--------|-----|
| Replay buffer | Turned **off** | Fought with Custom FFmpeg recording |
| Vertical Canvas backtrack | Turned **off** | Was erroring every time you started recording |
| VP9 custom flags | Added `-pix_fmt yuva420p ...` | More stable transparent WebM encoding |

These are in your **Transparent** profile already. You don't need to touch them unless you reset OBS.

---

## Files in this folder (cheat sheet)

| File | What it is |
|------|------------|
| **OBS-Crash-Fix-Simple-Guide.md** | ← You are here. Easy version. |
| **OBS-VP9-Stop-Crash-Fix-Report.md** | Nerd version with GitHub links and stack traces |
| **obs-ffmpeg-patched.dll** | The fixed plugin (copy of what's installed) |
| **apply-obs-fix.ps1** | Re-install the fix if OBS updates overwrite it → use `scripts/install.ps1` |
| **obs-ffmpeg-stop-crash.patch** | The code diff → in `patches/` |
| **obs-studio/** | Built automatically in `.build/` when you run `scripts/build.ps1` |

---

## If OBS updates and breaks again

OBS updates sometimes replace `obs-ffmpeg.dll` with the old buggy one.

**Steps:**

1. **Close OBS completely** (check Task Manager — no `obs64.exe`)
2. Run PowerShell **as Administrator**:

```powershell
git clone git@github.com:hockyy/obs-vp9-fix.git
cd obs-vp9-fix
powershell -ExecutionPolicy Bypass -File .\scripts\build.ps1
powershell -ExecutionPolicy Bypass -File .\scripts\install.ps1
```

3. Open OBS again
4. Record → Stop → confirm no crash

---

## How to undo the fix

Only if something goes weird and you want stock OBS back:

1. Close OBS
2. Run in Admin PowerShell:

```powershell
Copy-Item "C:\Program Files\obs-studio\obs-plugins\64bit\obs-ffmpeg.dll.bak" `
          "C:\Program Files\obs-studio\obs-plugins\64bit\obs-ffmpeg.dll" -Force
```

3. Reopen OBS — crashes will probably come back when stopping WebM recordings

---

## Quick test (30 seconds)

1. Open OBS → **Transparent** profile
2. Record **5–10 seconds**
3. Press **Stop**
4. Check:
   - [ ] OBS still open (not crashed)
   - [ ] New `.webm` in `C:\Users\miki\Videos`
   - [ ] Video plays with transparency

Do it 2–3 times in a row. That used to crash OBS almost every time. If you survive that, you're good.

---

## Is this "official" OBS?

No. OBS treats Custom FFmpeg + VP9 as **use at your own risk**. We patched it locally because you need transparent WebM and the stock plugin has a known stop-recording bug.

Similar reports exist on GitHub:
- [obsproject/obs-studio#10178](https://github.com/obsproject/obs-studio/issues/10178) — same crash on stop with VP9

If you ever want to contribute upstream, the patch is in `obs-ffmpeg-stop-crash.patch`.

---

## FAQ

**Q: Will my streams break?**  
A: No. This only affects the Custom FFmpeg **recording** path (your Transparent WebM setup). Streaming uses different code.

**Q: Do I need to rebuild anything myself?**  
A: No. It's already installed and working.

**Q: Why did the video save but OBS crash?**  
A: Saving finished first. The crash was cleanup after save.

**Q: What if I reinstall OBS?**  
A: Run `apply-obs-fix.ps1` again after reinstalling.

**Q: Is my backup safe to delete?**  
A: Keep `obs-ffmpeg.dll.bak` unless you're sure you never want to revert.

---

*Fixed 2026-07-12. OBS 32.1.2, Transparent profile, WebM/VP9 transparent recordings.*
