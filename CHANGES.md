# Aum v15 - what changed (drop these 10 files over your v14 .dart files)

No pubspec changes, no new packages.

## Why your reel did not match the reference
Your test output used ONE clip (the selfie with the lady) for all 14 shots. Cause: when the face filter
left only a few clips, the matcher fell back to "reuse the best clip" every time.
Fixed in clone.dart:
- Top-up pool: if fewer than 2x clips than shots, it adds clips from your whole source.
- A clip can repeat only with a DIFFERENT time window, never the same footage twice.
- Clip shorter than the shot -> gently slowed so the cut length still equals the reference.
- Cut detection finds cuts down to 0.2s (was 0.3s); minimum clip length is 0.15s (was 0.4s).
- Reference audio is extracted and used as the music, so cuts land on the same beats (toggle).
- Cloned reels no longer get the invented pan, vignette or colour grade -> closer to the reference.
- If Gemini is down or the key is missing, it still copies every cut and timing (never fails).

## Why editing was slow
Every tweak re-rendered the whole video with FFmpeg (600 ms wait + 5-30 s render + reload).
Now (editor.dart) the preview is LIVE: each clip plays in its own player, filters/zoom/flip/captions are
drawn by Flutter, next clip is preloaded. Edits show in ~0.1 s. FFmpeg only runs on Export.
Added "Quick save (720p)" for faster exports. Drafts auto-save every 2 s.
Note: Reverse is not shown live (shows a badge); it is applied on export.

## Home page (main.dart)
- "Extra instructions for Gemini" box + one-tap suggestion chips (used for copy and original reels).
- "No text on screen" switch: exact reference reel with no captions.
- "Use the reference audio" switch.
- Premium dark/glass UI, animated entrance, haptics, reference preview thumbnail, remembered settings.

## Not verified
I could not compile here (no Flutter SDK) - please build and send me any error line.
