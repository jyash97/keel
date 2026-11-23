# shoot.py — screenshot every src/*.html (#shot element) at deviceScaleFactor 2 into shots/.
import glob, os, sys
from playwright.sync_api import sync_playwright

ROOT = os.path.dirname(os.path.abspath(__file__))
only = sys.argv[1:]
with sync_playwright() as p:
    b = p.chromium.launch()
    ctx = b.new_context(device_scale_factor=2, viewport={"width": 1400, "height": 1000})
    page = ctx.new_page()
    for f in sorted(glob.glob(os.path.join(ROOT, "src", "*.html"))):
        name = os.path.splitext(os.path.basename(f))[0]
        if only and not any(name.startswith(o) for o in only):
            continue
        page.goto("file://" + f)
        page.wait_for_timeout(150)
        page.locator("#shot").screenshot(path=os.path.join(ROOT, "shots", name + ".png"))
        print("shot", name)
    b.close()
