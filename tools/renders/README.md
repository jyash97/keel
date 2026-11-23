# App renders (screenshots and the walkthrough video)

HTML replicas of Keel's screens, built from the SwiftUI code's colours, sizes and text, and the scripts that turn
them into screenshots and a walkthrough video. They are for the website, the README and launch posts, and for
reviewing a design without running the app. They are **not** the app: when Keel runs, real screenshots win.

Sample data only (projects called api, orbit and web); nothing here reads your Mac.

## Needs

- Python 3 with Playwright: `pip3 install playwright && python3 -m playwright install chromium`
- For the video: ffmpeg (`brew install ffmpeg`)

On a Mac the pages use the real system font (SF Pro). `src/keel.css` has a small negative letter-spacing meant for
Inter, the stand-in used on Linux; remove it if text looks tight.

## Screenshots

```sh
cd tools/renders
python3 screens_now.py && python3 screens_tabs.py && python3 screens_more.py   # writes src/*.html
python3 shoot.py                     # every page -> shots/<name>.png at 2x
python3 shoot.py 05 07               # only pages whose names start with 05 or 07
```

## Walkthrough video (1920x1080, 30 fps)

```sh
python3 video.py                     # writes src/walkthrough.html (the stage and the timeline)
python3 film.py preview 4600 23900   # full-size stills at those times (ms) in frames/
python3 film.py render               # one file per scene in scenes/
python3 film.py concat               # joins them into keel-walkthrough.mp4
```

To change one scene: edit `timeline.js` or `video.py`, then `python3 film.py render 04 && python3 film.py concat`.

## Files

| File | What it is |
|---|---|
| `src/tokens.css`, `src/keel.css` | Keel's design tokens (from `Sources/Keel/DesignSystem/Tokens.swift`) and the shared component styles |
| `lib.py`, `chrome.py`, `now.py` | HTML builders for rows, buttons, meters, the panel, menu bar and Now tab parts |
| `screens_now.py`, `screens_tabs.py`, `screens_more.py` | The pages: Now, Memory, Cleanup, Skills, Settings, onboarding, notifications, menu bar |
| `shoot.py` | Screenshots every page |
| `video.py`, `timeline.js`, `film.py` | The walkthrough's stage, its frame-by-frame timeline, and the renderer |

When the app's look or words change, update the matching builder so renders stay true to the code.
