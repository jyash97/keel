# film.py — films src/walkthrough.html at 1920x1080 (1536x864 CSS px, deviceScaleFactor 1.25), 30 fps.
#   python3 film.py preview 4600 23900 ...   -> frames/preview-<ms>.jpg (full-size stills at those times)
#   python3 film.py render [scene-prefix ...] -> scenes/<name>.mp4 (one encoded file per scene), then
#   python3 film.py concat                    -> keel-walkthrough.mp4 (concat demuxer, -c copy)
import os, shutil, subprocess, sys
from playwright.sync_api import sync_playwright

ROOT = os.path.dirname(os.path.abspath(__file__))
PAGE = "file://" + os.path.join(ROOT, "src", "walkthrough.html")
FFMPEG = shutil.which("ffmpeg") or "ffmpeg"   # brew install ffmpeg
FPS = 30
ENC = ["-c:v", "libx264", "-preset", "veryfast", "-crf", "18", "-pix_fmt", "yuv420p", "-r", str(FPS),
       "-profile:v", "high", "-movflags", "+faststart", "-an"]


def open_page(p):
    b = p.chromium.launch()
    ctx = b.new_context(viewport={"width": 1536, "height": 864}, device_scale_factor=1.25)
    page = ctx.new_page()
    page.goto(PAGE)
    page.evaluate("document.fonts.ready")
    page.wait_for_timeout(300)
    return b, page


def shot(page):
    return page.screenshot(type="jpeg", quality=92, clip={"x": 0, "y": 0, "width": 1536, "height": 864})


def preview(times):
    os.makedirs(os.path.join(ROOT, "frames"), exist_ok=True)
    with sync_playwright() as p:
        b, page = open_page(p)
        for t in sorted(times):
            page.evaluate(f"seek({t})")
            path = os.path.join(ROOT, "frames", f"preview-{t:05d}.jpg")
            with open(path, "wb") as f:
                f.write(shot(page))
            print(path)
        b.close()


def render(only):
    os.makedirs(os.path.join(ROOT, "scenes"), exist_ok=True)
    with sync_playwright() as p:
        b, page = open_page(p)
        scenes = page.evaluate("window.SCENES")
        for sc in scenes:
            if only and not any(sc["name"].startswith(o) for o in only):
                continue
            f0, f1 = round(sc["start"] * FPS / 1000), round(sc["end"] * FPS / 1000)
            out = os.path.join(ROOT, "scenes", sc["name"] + ".mp4")
            tmp = os.path.join(ROOT, "scenes", sc["name"] + ".part.mp4")
            proc = subprocess.Popen([FFMPEG, "-y", "-loglevel", "error", "-f", "image2pipe", "-framerate", str(FPS),
                                     "-c:v", "mjpeg", "-i", "-"] + ENC + [tmp], stdin=subprocess.PIPE)
            for f in range(f0, f1):
                page.evaluate(f"seek({f * 1000 / FPS})")
                proc.stdin.write(shot(page))
            proc.stdin.close()
            if proc.wait() == 0:
                os.replace(tmp, out)
                print("scene", sc["name"], f1 - f0, "frames")
            else:
                print("FAILED", sc["name"])
                sys.exit(1)
        b.close()


def concat():
    scenes_dir = os.path.join(ROOT, "scenes")
    names = sorted(n for n in os.listdir(scenes_dir) if n.endswith(".mp4") and ".part" not in n)
    lst = os.path.join(scenes_dir, "list.txt")
    with open(lst, "w") as f:
        f.writelines(f"file '{os.path.join(scenes_dir, n)}'\n" for n in names)
    tmp = os.path.join(ROOT, "keel-walkthrough.part.mp4")
    r = subprocess.run([FFMPEG, "-y", "-loglevel", "error", "-f", "concat", "-safe", "0", "-i", lst, "-c", "copy",
                        "-movflags", "+faststart", tmp])
    if r.returncode == 0:
        os.replace(tmp, os.path.join(ROOT, "keel-walkthrough.mp4"))
        print("joined", len(names), "scenes")


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "preview":
        preview([int(x) for x in sys.argv[2:]])
    elif cmd == "render":
        render(sys.argv[2:])
    elif cmd == "concat":
        concat()
