# Promo videos

Hand-drawn HTML scenes rendered to vertical video (1080x1920, 18 s) for
Saenggak's own Shorts, Reels and TikTok. See `deploy/PROMO.md` for how they
are written, reviewed, approved and posted.

- `scenes/*.html`: one scene each, drawn on a canvas as a function of time
  (`window.renderAt(t)`), so every frame is the same on every machine. The
  words come from `window.DATA` (`lines`, `question`, `tagline`); open a scene
  in a browser to watch it play with sample words.
- `scenes/lib.js`: shared drawing (wobbly hand-drawn lines, handwriting reveal,
  grain, the closing card) and the layout checks that report words outside
  the safe area.
- `music.mjs`: each scene's own piece of music, written in code: key, tempo,
  four chords, a piano or music-box melody drawn from the chord tones (the
  same every time), a soft pad and a small room reverb. Nothing to license.
- `render.mjs`: renders one scene with Playwright and ffmpeg, with its music,
  and writes the video, a poster, three review frames and a report.
  `node render.mjs --template rain-window --data words.json --out out`
- `daily.mjs`: the morning job (`.github/workflows/promo-video.yml`).
- `preview.mjs`: a contact sheet of stills, for working on a scene.

Needs ffmpeg and the Noto CJK fonts (`apt install ffmpeg fonts-noto-cjk`).
