// @ts-nocheck
// keel-scene.ts: everything that moves on the landing page. It is a plain class, not React: `measure()` reads
// the scroll position into the story's progress `p`, `frame(now)` runs the animation loop (the hero's water
// and wake, the shader wallpaper, the boat at the bottom, the physics desk), and `renderVals()` turns the
// state into the values the section components draw (`v.memText`, `v.panelOpacity`, ...). `useScene()`
// (./use-scene.ts) connects it to React. STORY.md explains the model: read it before changing a number.
//
// The story's words and cast are in ./story-script.ts, its moments in ./timeline.ts, the ids it looks up in
// ./dom-ids.ts, the colour theme in ../theme.ts.
//
// Type checking is off for this file (it began as a design tool's script and is still mostly untyped), but
// the shape of `renderVals()` is the contract with the sections: `SceneVals` (./types.ts) is inferred from it.
//
// The mesh-gradient shader is from @paper-design/shaders (Apache-2.0), https://shaders.paper.design.
import { SceneBase } from './scene-base';
import { site } from '../site';
import { track } from '../analytics';
import { applyTheme, readTheme, saveTheme, systemPrefersDark } from '../theme';
import { IDS, SEL, NAV_SECTIONS, chipId } from './dom-ids';
import { T } from './timeline';
import {
  ACTIONS,
  CAPTIONS,
  FIRE_ASIDE,
  FIRE_CAPTION,
  FIRE_CAPTION_CLEANING,
  ITEMS,
  ITEM_TAGS,
  NOTES,
  PROTECTED_TAG,
  TERMINAL,
  TERM_COLORS,
} from './story-script';

/** Height of the sticky header: the story's stage sticks just below it. */
const HEADER_H = 64;

export class KeelScene extends SceneBase {
  // ---- Handlers. Created once, so React sees the same function every render; they read the state when called.
  toggleMenu = () => {
    if (!this.state.menuOpen) track('nav_menu_opened');
    this.setState({ menuOpen: !this.state.menuOpen });
  };
  closeMenu = () => {
    if (this.state.menuOpen) this.setState({ menuOpen: false });
  };
  /** The theme button cycles Auto -> Light -> Dark ("Auto" is stored as 'system', see ../theme.ts). */
  cycleTheme = () => {
    const pref = this.state.themePref || 'system';
    const to = pref === 'system' ? 'light' : pref === 'light' ? 'dark' : 'system';
    this.setTheme(to);
    track('theme_toggled', { to });
  };
  /** The physics desk: "Open Keel" (the menu bar icon) runs the cleanup by hand. */
  runKeel = () => {
    if (this._P) this.physStartCleanup();
  };
  /** The physics desk: click the Trash to empty it. */
  emptyTrash = () => {
    if (this._P && this._P.inTrash > 0) this._P.emptied = true;
  };
  /** "Replay" at the end of the story: back to the top, and the day starts again. */
  replay = () => {
    if (this._P) {
      this.physReset();
      this._P.hold = true;
    }
    const el = document.getElementById(IDS.story);
    if (el)
      window.scrollTo({
        top: el.getBoundingClientRect().top + window.scrollY - HEADER_H,
        behavior: this.state.reduced ? 'auto' : 'smooth',
      });
  };

  componentDidMount() {
    this._raf = 0;
    this._time = 0;
    this._last = 0;
    this._shaders = {};
    this._visible = {};
    this._idle = false;
    this._unmounted = false;
    const pref = readTheme();
    const dark = systemPrefersDark();
    applyTheme(pref, dark);
    try {
      this._mq = window.matchMedia('(prefers-color-scheme: dark)');
      this._onScheme = (ev) => {
        this.setState({ systemDark: ev.matches });
        if ((this.state.themePref || 'system') === 'system') applyTheme('system', ev.matches);
      };
      if (this._mq.addEventListener) this._mq.addEventListener('change', this._onScheme);
    } catch (e) {
      this._mq = null;
    }
    this.setState({ themePref: pref, systemDark: dark });
    this._onScroll = () => {
      if (this._raf) return;
      this._raf = window.requestAnimationFrame(() => {
        this._raf = 0;
        this.measure();
      });
    };
    window.addEventListener('scroll', this._onScroll, { passive: true });
    window.addEventListener('resize', this._onScroll);
    // The loop only runs while the story or the water section is on screen (see frame()).
    try {
      if ('IntersectionObserver' in window) {
        this._io = new IntersectionObserver((entries) => {
          entries.forEach((e) => {
            this._visible[e.target.id] = e.isIntersecting;
            // CSS pauses the sections' own animations while they are offscreen (landing.css, .is-offscreen)
            if (e.target.id === IDS.story || e.target.id === IDS.waterSection)
              e.target.classList.toggle('is-offscreen', !e.isIntersecting);
          });
          this.wake();
        });
        [IDS.story, IDS.waterSection].forEach((id) => {
          const el = document.getElementById(id);
          if (el) this._io.observe(el);
        });
      }
    } catch (e) {
      this._io = null;
    }
    this.measure();
    // The WebGL wallpaper is decoration: it starts on the first sign of a visitor (scroll, pointer, key), so the
    // first paint, the lab tools' idle page and anyone who only reads never pay for it. Until then the CSS
    // gradient on #keel-wallpaper stands in (landing.css).
    const wakeEvents = ['scroll', 'wheel', 'pointerdown', 'pointermove', 'touchstart', 'keydown'];
    this._offShaderStart = () => wakeEvents.forEach((n) => window.removeEventListener(n, this._armShaders));
    this._armShaders = () => {
      this._shadersReady = true;
      this._offShaderStart();
    };
    wakeEvents.forEach((n) => window.addEventListener(n, this._armShaders, { passive: true }));
    this._loop = (now) => {
      this.frame(now);
    };
    this._loopId = window.requestAnimationFrame(this._loop);
  }
  componentWillUnmount() {
    this._unmounted = true;
    window.removeEventListener('scroll', this._onScroll);
    window.removeEventListener('resize', this._onScroll);
    if (this._offShaderStart) this._offShaderStart();
    if (this._raf) window.cancelAnimationFrame(this._raf);
    if (this._loopId) window.cancelAnimationFrame(this._loopId);
    if (this._io) this._io.disconnect();
    if (this._upAnywhere) window.removeEventListener('mouseup', this._upAnywhere);
    if (this._mq && this._mq.removeEventListener) this._mq.removeEventListener('change', this._onScheme);
    this._P = null;
  }
  /** Called once Matter.js has loaded (use-scene.ts puts it on `window.Matter` first): turns the desk physical. */
  enablePhysics() {
    if (this._unmounted || this._P || this.prefersReducedMotion()) return;
    if (this.physInit()) this.setState({ physics: true });
  }
  prefersReducedMotion() {
    try {
      return window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    } catch (e) {
      return false;
    }
  }
  /** The loop stops itself when nothing animated is on screen; scrolling something back in restarts it. */
  isActive() {
    return !(this._visible[IDS.story] === false && this._visible[IDS.waterSection] === false);
  }
  wake() {
    if (!this._idle || this._unmounted || !this.isActive()) return;
    this._idle = false;
    this._last = 0;
    this._loopId = window.requestAnimationFrame(this._loop);
  }
  measure() {
    const vh = window.innerHeight || 900;
    // the header shows its line once the page has scrolled, and marks the section in view
    const scrolled = (window.scrollY || 0) > 8;
    let navAt = '';
    NAV_SECTIONS.forEach((id) => {
      const el = document.getElementById(id);
      if (el && el.getBoundingClientRect().top < 140) navAt = id;
    });
    const ft = document.querySelector(SEL.footer);
    if (ft && ft.getBoundingClientRect().top < vh * 0.6) navAt = '';
    const s0 = this.state;
    if (s0.scrolled !== scrolled || s0.navAt !== navAt) this.setState({ scrolled: scrolled, navAt: navAt });
    const narrow = (window.innerWidth || 1440) < 760;
    // p: how far the sticky stage has travelled through the story section (STORY.md). The stage's height is
    // CSS (--stageH, landing.css); its real height is read here, so the two can never disagree.
    let p = 0;
    const story = document.getElementById(IDS.story);
    if (story) {
      const stage = document.querySelector(SEL.stage);
      const r = story.getBoundingClientRect();
      const span = r.height - (stage ? stage.getBoundingClientRect().height : r.height / 10);
      p = span > 0 ? Math.min(1, Math.max(0, -(r.top - HEADER_H) / span)) : 0;
    }
    const reduced = this.prefersReducedMotion();
    const s = this.state;
    if (s.p !== p || s.reduced !== reduced || s.narrow !== narrow) {
      this.setState({ p: p, reduced: reduced, narrow: narrow });
    }
  }
  isDark() {
    const s = this.state;
    const pref = s.themePref || 'system';
    if (pref === 'dark') return true;
    if (pref === 'light') return false;
    return s.systemDark !== false;
  }
  setTheme(pref) {
    saveTheme(pref);
    applyTheme(pref, this.state.systemDark);
    this.setState({ themePref: pref });
  }

  // ---- Paper mesh gradient (from @paper-design/shaders, Apache-2.0, https://shaders.paper.design) ----
  vertexSource() {
    return '#version 300 es\nprecision mediump float;\nlayout(location = 0) in vec4 a_position;\nuniform vec2 u_resolution;\nuniform float u_scale;\nout vec2 v_objectUV;\nvoid main() {\n  gl_Position = a_position;\n  vec2 uv = a_position.xy * .5;\n  v_objectUV = uv * u_resolution / max(u_resolution.x, u_resolution.y) / u_scale;\n}\n';
  }
  fragmentSource() {
    return `#version 300 es
precision mediump float;
uniform float u_time;
uniform vec4 u_colors[10];
uniform float u_colorsCount;
uniform float u_distortion;
uniform float u_swirl;
uniform float u_grainMixer;
uniform float u_grainOverlay;
in vec2 v_objectUV;
out vec4 fragColor;
#define TWO_PI 6.28318530718
#define PI 3.14159265358979323846
vec2 rotate(vec2 uv, float th) {
  return mat2(cos(th), sin(th), -sin(th), cos(th)) * uv;
}
float hash21(vec2 p) {
  p = fract(p * vec2(0.3183099, 0.3678794)) + 0.1;
  p += dot(p, p + 19.19);
  return fract(p.x * p.y);
}
float valueNoise(vec2 st) {
  vec2 i = floor(st);
  vec2 f = fract(st);
  float a = hash21(i);
  float b = hash21(i + vec2(1.0, 0.0));
  float c = hash21(i + vec2(0.0, 1.0));
  float d = hash21(i + vec2(1.0, 1.0));
  vec2 u = f * f * (3.0 - 2.0 * f);
  float x1 = mix(a, b, u.x);
  float x2 = mix(c, d, u.x);
  return mix(x1, x2, u.y);
}
float noise(vec2 n, vec2 seedOffset) {
  return valueNoise(n + seedOffset);
}
vec2 getPosition(int i, float t) {
  float a = float(i) * .37;
  float b = .6 + fract(float(i) / 3.) * .9;
  float c = .8 + fract(float(i + 1) / 4.);
  float x = sin(t * b + a);
  float y = cos(t * c + a * 1.5);
  return .5 + .5 * vec2(x, y);
}
void main() {
  vec2 uv = v_objectUV;
  uv += .5;
  vec2 grainUV = uv * 1000.;
  float mixerGrain = 0.;
  if (u_grainMixer > 0.) {
    mixerGrain = .4 * u_grainMixer * (noise(grainUV, vec2(0.)) - .5);
  }
  const float firstFrameOffset = 41.5;
  float t = .5 * (u_time + firstFrameOffset);
  float radius = smoothstep(0., 1., length(uv - .5));
  float center = 1. - radius;
  for (float i = 1.; i <= 2.; i++) {
    uv.x += u_distortion * center / i * sin(t + i * .4 * smoothstep(.0, 1., uv.y)) * cos(.2 * t + i * 2.4 * smoothstep(.0, 1., uv.y));
    uv.y += u_distortion * center / i * cos(t + i * 2. * smoothstep(.0, 1., uv.x));
  }
  vec2 uvRotated = uv;
  uvRotated -= vec2(.5);
  float angle = 3. * u_swirl * radius;
  uvRotated = rotate(uvRotated, -angle);
  uvRotated += vec2(.5);
  vec3 color = vec3(0.);
  float opacity = 0.;
  float totalWeight = 0.;
  for (int i = 0; i < 10; i++) {
    if (i >= int(u_colorsCount)) break;
    vec2 pos = getPosition(i, t) + mixerGrain;
    vec3 colorFraction = u_colors[i].rgb * u_colors[i].a;
    float opacityFraction = u_colors[i].a;
    float dist = length(uvRotated - pos);
    dist = pow(dist, 3.5);
    float weight = 1. / (dist + 1e-3);
    color += colorFraction * weight;
    opacity += opacityFraction * weight;
    totalWeight += weight;
  }
  color /= max(1e-4, totalWeight);
  opacity /= max(1e-4, totalWeight);
  if (u_grainOverlay > 0.) {
    float grainOverlay = valueNoise(rotate(grainUV, 1.) + vec2(3.));
    grainOverlay = mix(grainOverlay, valueNoise(rotate(grainUV, 2.) + vec2(-1.)), .5);
    grainOverlay = pow(grainOverlay, 1.3);
    float grainOverlayV = grainOverlay * 2. - 1.;
    vec3 grainOverlayColor = vec3(step(0., grainOverlayV));
    float grainOverlayStrength = u_grainOverlay * abs(grainOverlayV);
    grainOverlayStrength = pow(grainOverlayStrength, .8);
    color = mix(color, grainOverlayColor, .35 * grainOverlayStrength);
    opacity += .5 * grainOverlayStrength;
  }
  opacity = clamp(opacity, 0., 1.);
  fragColor = vec4(color, opacity);
}
`;
  }
  makeShader(canvas) {
    let gl = null;
    try {
      gl = canvas.getContext('webgl2', {
        alpha: true,
        premultipliedAlpha: true,
        antialias: false,
        failIfMajorPerformanceCaveat: true,
      });
    } catch (e) {
      gl = null;
    }
    if (!gl) return null;
    // No GPU (WebGL drawn by the CPU, as on some old Macs and in lab browsers such as PageSpeed's): the
    // animated background would cost the main thread more than it is worth. The plain background stays.
    try {
      const info = gl.getExtension('WEBGL_debug_renderer_info');
      const renderer = info ? String(gl.getParameter(info.UNMASKED_RENDERER_WEBGL)) : '';
      if (/swiftshader|llvmpipe|software|basic render/i.test(renderer)) return null;
    } catch (e) {
      /* keep going: unknown renderer */
    }
    const compile = (type, src) => {
      const sh = gl.createShader(type);
      gl.shaderSource(sh, src);
      gl.compileShader(sh);
      if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) {
        gl.deleteShader(sh);
        return null;
      }
      return sh;
    };
    const vs = compile(gl.VERTEX_SHADER, this.vertexSource());
    const fs = compile(gl.FRAGMENT_SHADER, this.fragmentSource());
    if (!vs || !fs) return null;
    const prog = gl.createProgram();
    gl.attachShader(prog, vs);
    gl.attachShader(prog, fs);
    gl.linkProgram(prog);
    if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) return null;
    const buf = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, buf);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
    const names = [
      'u_time',
      'u_resolution',
      'u_scale',
      'u_colors',
      'u_colorsCount',
      'u_distortion',
      'u_swirl',
      'u_grainMixer',
      'u_grainOverlay',
    ];
    const loc = {};
    names.forEach((n) => {
      loc[n] = gl.getUniformLocation(prog, n);
    });
    return { canvas: canvas, gl: gl, prog: prog, buf: buf, loc: loc, colors: new Float32Array(40) };
  }
  hex(h) {
    const n = parseInt(h.slice(1), 16);
    return [((n >> 16) & 255) / 255, ((n >> 8) & 255) / 255, (n & 255) / 255];
  }
  mixPalette(a, b, t) {
    return a.map((c, i) => {
      const x = this.hex(c);
      const y = this.hex(b[i]);
      return [x[0] + (y[0] - x[0]) * t, x[1] + (y[1] - x[1]) * t, x[2] + (y[2] - x[2]) * t];
    });
  }
  // The calm palette is also the CSS stand-in on #keel-wallpaper (--wpA..--wpD in landing.css): change both.
  wallpaper(dark, hot, res) {
    const calm = dark ? ['#121417', '#1E2A3A', '#171C24', '#2B3A50'] : ['#EFF1F3', '#D3DCE7', '#F7F7F5', '#BCCADB'];
    const heat = dark ? ['#2A0705', '#9E1B10', '#E5341F', '#4F0E08'] : ['#FDD9D1', '#F2735A', '#FBB3A1', '#F5B6A6'];
    const well = dark ? ['#0D141C', '#13314F', '#1D4B72', '#0B1622'] : ['#EAF1F8', '#C7DAEE', '#F7F7F5', '#A9C6E3'];
    const a = this.mixPalette(calm, heat, hot);
    const b = well.map((c) => this.hex(c));
    return a.map((c, i) => [
      c[0] + (b[i][0] - c[0]) * res,
      c[1] + (b[i][1] - c[1]) * res,
      c[2] + (b[i][2] - c[2]) * res,
    ]);
  }
  draw(s, colors, distortion, grain, t) {
    const gl = s.gl;
    // The mesh gradient is a soft blur: at 0.6 of a CSS pixel it looks the same and costs a fraction of the
    // GPU (or CPU, where WebGL runs in software, as in PageSpeed's lab browser).
    const dpr = 0.6;
    const w = Math.max(1, Math.round(s.canvas.clientWidth * dpr));
    const h = Math.max(1, Math.round(s.canvas.clientHeight * dpr));
    if (s.canvas.width !== w || s.canvas.height !== h) {
      s.canvas.width = w;
      s.canvas.height = h;
    }
    gl.viewport(0, 0, w, h);
    gl.useProgram(s.prog);
    gl.bindBuffer(gl.ARRAY_BUFFER, s.buf);
    gl.enableVertexAttribArray(0);
    gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
    s.colors.fill(0);
    colors.forEach((c, i) => {
      s.colors[i * 4] = c[0];
      s.colors[i * 4 + 1] = c[1];
      s.colors[i * 4 + 2] = c[2];
      s.colors[i * 4 + 3] = 1;
    });
    gl.uniform1f(s.loc.u_time, t);
    gl.uniform2f(s.loc.u_resolution, w, h);
    gl.uniform1f(s.loc.u_scale, 1);
    gl.uniform4fv(s.loc.u_colors, s.colors);
    gl.uniform1f(s.loc.u_colorsCount, colors.length);
    gl.uniform1f(s.loc.u_distortion, distortion);
    gl.uniform1f(s.loc.u_swirl, 0.12);
    gl.uniform1f(s.loc.u_grainMixer, 0);
    gl.uniform1f(s.loc.u_grainOverlay, grain);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  }
  /** A progress value that goes 0 -> 1 over a [start, end] range of the timeline (`T`). */
  win(p, range) {
    return this.seg(p, range[0], range[1]);
  }
  frame(now) {
    // Nothing animated is on screen (neither the story nor the water section): stop. The loop is not
    // rescheduled; the IntersectionObserver calls wake() when one of them comes back.
    if (!this.isActive()) {
      this._idle = true;
      return;
    }
    this._loopId = window.requestAnimationFrame(this._loop);
    const dt = this._last ? Math.min(0.05, (now - this._last) / 1000) : 0;
    this._last = now;
    const st = this.state;
    const p = typeof st.p === 'number' ? st.p : 0;
    const reduced = !!st.reduced;
    const phys = this._P && st.physics && !reduced;
    if (phys) this.physStep(now, p);
    let hot = this.win(p, T.heat) * (1 - this.win(p, T.cool));
    let res = this.win(p, T.water);
    if (phys) {
      // The wallpaper follows the real memory pressure, so throwing things away cools it down.
      const ph = this.state.ph;
      const cleaning = !!this._P.cleanStart;
      const target = cleaning ? 0 : ph ? this.clamp((ph.mem / 32 - 0.55) / 0.35) : 0;
      this._hot = (this._hot || 0) + (target - (this._hot || 0)) * Math.min(1, dt * 2.5);
      hot = this._hot;
      res = cleaning ? Math.max(res, this.clamp((now - this._P.cleanStart) / 2500)) : res;
    }
    if (!reduced) this._time += dt * (0.3 + hot * 2.2);
    const dark = this.isDark();
    // The wallpaper shader draws at most 30 times a second, and only once the visitor has shown up (see
    // componentDidMount).
    if (this._shadersReady && now - (this._shaderAt || 0) >= 33) {
      this._shaderAt = now;
      this.drawWallpaper(dark, hot, res, reduced);
    }
    this.underwater(now, dt, dark, reduced);
    this.heroWake(dt, dark, reduced, p);
  }
  drawWallpaper(dark, hot, res, reduced) {
    const id = IDS.wallpaper;
    const el = document.getElementById(id);
    if (!el) return;
    if (!this._ctxBound) this._ctxBound = new WeakSet();
    if (!this._ctxBound.has(el)) {
      // A lost WebGL context (GPU reset, the browser reclaiming contexts) must not be fatal: say we handle it,
      // draw nothing meanwhile (the CSS gradient shows), and rebuild the program when it is restored.
      this._ctxBound.add(el);
      el.addEventListener('webglcontextlost', (e) => {
        e.preventDefault();
        if (this._shaders[id]) this._shaders[id].lost = true;
      });
      el.addEventListener('webglcontextrestored', () => {
        delete this._shaders[id];
      });
    }
    let s = this._shaders[id];
    if (!s || s.canvas !== el) {
      s = this.makeShader(el) || { canvas: el, failed: true };
      this._shaders[id] = s;
      if (this._io) this._io.observe(el);
    }
    if (s.failed || s.lost) return;
    if (this._visible[id] === false) return;
    if (reduced) {
      // Reduced motion: the picture does not move, so draw once and again only when it would look different.
      const key = [dark ? 1 : 0, hot.toFixed(3), res.toFixed(3), el.clientWidth, el.clientHeight].join();
      if (s.key === key) return;
      s.key = key;
    }
    this.draw(s, this.wallpaper(dark, hot, res), 0.85, dark ? 0.1 : 0.06, this._time);
  }

  // ---- Hero boat: the water and the outboard's wash ----
  // Two canvases in the hero. #keel-sea sits behind the boat: when the motor starts, the small patch of
  // sea under the boat widens to the full width so the boat has water to run on. #keel-wake sits in front:
  // bubbles from the propeller under the water, churned foam on the surface, a rooster tail of spray
  // behind the stern and spray at the bow, plus the transverse waves the hull leaves on the waterline.
  // Everything is in screen space, so the foam stays where it was thrown while the boat runs from it.
  heroWake(dt, dark, reduced, p) {
    const seaEl = document.getElementById(IDS.heroSea);
    const cv = document.getElementById(IDS.heroWake);
    const svg = document.querySelector(SEL.heroBoatSvg);
    if (!cv || !seaEl || !svg) return;
    const W =
      this._wake ||
      (this._wake = { parts: [], last: null, v: 0, amp: 0, lam: 0, t: 0, burst: false, clear: false, sx: 0 });
    const rev = this.win(p, T.boatMotor);
    const active = !reduced && p < T.wakeOff;
    const blank = () => {
      [seaEl, cv].forEach((el) => {
        const c0 = el.getContext('2d');
        if (c0) c0.clearRect(0, 0, el.width, el.height);
      });
    };
    if (!active || (rev <= 0 && W.parts.length === 0)) {
      if (!W.clear) {
        blank();
        W.clear = true;
      }
      W.last = null;
      W.v = 0;
      W.amp = 0;
      if (p <= 0.001) W.burst = false;
      if (!active) W.parts.length = 0;
      return;
    }
    const cr = cv.getBoundingClientRect();
    const sr = svg.getBoundingClientRect();
    if (cr.width < 2 || sr.width < 2) {
      if (!W.clear) {
        blank();
        W.clear = true;
      }
      return;
    }
    W.clear = false;
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const cw = cr.width;
    const ch = cr.height;
    [seaEl, cv].forEach((el) => {
      if (el.width !== Math.round(cw * dpr) || el.height !== Math.round(ch * dpr)) {
        el.width = Math.round(cw * dpr);
        el.height = Math.round(ch * dpr);
      }
    });
    const sctx = seaEl.getContext('2d');
    const ctx = cv.getContext('2d');
    if (!sctx || !ctx) return;
    const k = sr.width / 300;
    const go = this.win(p, T.boatLeaves);
    const boatX = go * go * go * 1400;
    const lift = (-Math.min(1, go * 3) * 2.6 * (1 - this.win(p, T.boatSettles)) * Math.PI) / 180;
    const dy = -Math.min(1, go * 4) * 1.8;
    const ox = sr.left - cr.left;
    const oy = sr.top - cr.top;
    // a point on the boat, in its own drawing units (before its translate(49 0)), to canvas pixels
    const pt = (lx, ly) => {
      const x0 = lx + 49 - 149;
      const y0 = ly - 110;
      const c = Math.cos(lift);
      const s = Math.sin(lift);
      return [ox + (x0 * c - y0 * s + 149 + boatX) * k, oy + (x0 * s + y0 * c + 110 + dy) * k];
    };
    const wl = oy + 110 * k;
    const prop = pt(7.6, 125);
    const stern = pt(14, 110);
    const bow = pt(174, 109);
    let v = 0;
    if (W.last !== null && dt > 0) v = (stern[0] - W.last[0]) / dt;
    const prev = W.last || stern;
    W.last = stern;
    v = Math.max(-4000 * k, Math.min(4000 * k, v));
    W.v += (v - W.v) * Math.min(1, dt * 12);
    const dir = W.v < 0 ? -1 : 1;
    const sp = this.clamp(Math.abs(W.v) / (560 * k));
    W.t += dt;
    W.amp += (sp - W.amp) * (sp > W.amp ? Math.min(1, dt * 5) : Math.min(1, dt * 0.45));
    W.lam += (sp - W.lam) * Math.min(1, dt * 2);
    W.sx = stern[0];
    const onScreen = prop[0] < cw + 40 * k && prop[0] > -40 * k;
    const running = rev > 0 && onScreen;
    const parts = W.parts;
    const rnd = (a, b) => a + Math.random() * (b - a);
    const along = () => {
      const u = Math.random();
      return [prev[0] + (stern[0] - prev[0]) * u, prev[1] + (stern[1] - prev[1]) * u, u];
    };
    const propAt = (u) => [prop[0] - (stern[0] - prev[0]) * (1 - u), prop[1]];
    const add = (o) => {
      if (parts.length < 1600) parts.push(o);
    };
    const count = (rate) => Math.floor(rate * dt + Math.random());
    if (running) {
      // the motor catches: a burst of exhaust from the propeller hub, a shove of foam at the stern
      if (!W.burst) {
        W.burst = true;
        for (let i = 0; i < 34; i++)
          add({
            kind: 0,
            x: prop[0] + rnd(-3, 3) * k,
            y: prop[1] + rnd(-2, 2) * k,
            vx: rnd(-70, 10) * k,
            vy: rnd(-40, 30) * k,
            r: rnd(0.5, 2.1) * k,
            life: rnd(0.8, 1.8),
            age: 0,
            ph: rnd(0, 6),
          });
        for (let i = 0; i < 10; i++)
          add({
            kind: 1,
            x: stern[0] + rnd(-10, 2) * k,
            y: wl + rnd(-0.6, 1.2) * k,
            vx: rnd(-40, -5) * k,
            vy: 0,
            r: rnd(1.5, 4) * k,
            life: rnd(0.8, 1.6),
            age: 0,
            ph: rnd(0, 6),
          });
      }
      // idling and under way: bubbles stream out of the propeller, thrown back against the motion
      const nb = count(30 + 520 * sp);
      for (let i = 0; i < nb; i++) {
        const a = along();
        const pa = propAt(a[2]);
        add({
          kind: 0,
          x: pa[0] + rnd(-2, 2) * k,
          y: pa[1] + rnd(-2.5, 2.5) * k,
          vx: -dir * rnd(20, 60) * k - W.v * rnd(0.05, 0.25),
          vy: rnd(-25, 25) * k,
          r: rnd(0.35, 1.3) * k,
          life: rnd(0.5, 1.4),
          age: 0,
          ph: rnd(0, 6),
        });
      }
      // aerated water: a soft white cloud the propeller leaves under the surface
      const nc = count(30 + 260 * sp);
      for (let i = 0; i < nc; i++) {
        const a = along();
        const pa = propAt(a[2]);
        add({
          kind: 3,
          x: pa[0] + rnd(-3, 3) * k,
          y: pa[1] + rnd(-4, 1.5) * k,
          vx: -dir * rnd(10, 50) * k - W.v * rnd(0.02, 0.12),
          vy: rnd(-10, 3) * k,
          r: rnd(2.5, 6.5) * k * (0.7 + sp * 0.7),
          life: rnd(0.7, 1.6),
          age: 0,
          ph: 0,
        });
      }
      // churned foam where the wash breaks the surface
      const nf = count(18 + 340 * sp);
      for (let i = 0; i < nf; i++) {
        const a = along();
        add({
          kind: 1,
          x: a[0] - dir * rnd(0, 14) * k,
          y: wl + rnd(-0.9, 1.6) * k,
          vx: -dir * rnd(5, 70) * k * (0.3 + sp),
          vy: 0,
          r: rnd(1.2, 4.2) * k * (0.6 + sp * 0.8),
          life: rnd(1.0, 2.6),
          age: 0,
          ph: rnd(0, 6),
        });
      }
      // rooster tail: spray thrown up and back from the stern, falling back into the wake
      if (sp > 0.12) {
        const ns = count(160 * sp);
        for (let i = 0; i < ns; i++) {
          const a = along();
          const s2 = rnd(0.4, 1.0);
          add({
            kind: 2,
            x: a[0] - dir * rnd(0, 6) * k,
            y: wl - rnd(0, 2) * k,
            vx: -dir * Math.min(520 * k, Math.abs(W.v) * rnd(0.1, 0.38)),
            vy: -rnd(50, 170) * k * (0.35 + sp * 0.8) * s2,
            r: rnd(0.45, 1.3) * k,
            life: 2.5,
            age: 0,
            ph: 0,
          });
        }
      }
      // bow spray once the hull is planing
      if (sp > 0.3) {
        const nbw = count(70 * sp);
        for (let i = 0; i < nbw; i++)
          add({
            kind: 2,
            x: bow[0] + rnd(-6, 2) * k,
            y: wl - rnd(0, 1.5) * k,
            vx: dir * rnd(0, 0.18) * Math.abs(W.v) - dir * rnd(0, 40) * k,
            vy: -rnd(25, 85) * k * sp,
            r: rnd(0.4, 1.0) * k,
            life: 2.5,
            age: 0,
            ph: 0,
          });
      }
    }
    // move
    const g = 560 * k;
    for (let i = parts.length - 1; i >= 0; i--) {
      const o = parts[i];
      o.age += dt;
      if (o.kind === 0) {
        o.vx *= Math.exp(-3.2 * dt);
        o.vy = o.vy * Math.exp(-2.4 * dt) - 55 * k * dt;
        o.x += (o.vx + Math.sin(o.age * 11 + o.ph) * 9 * k) * dt;
        o.y += o.vy * dt;
        if (o.y < wl + 1.2 * k) {
          o.age = o.life;
          if (Math.random() < 0.3)
            add({
              kind: 1,
              x: o.x,
              y: wl + rnd(-0.4, 0.8) * k,
              vx: 0,
              vy: 0,
              r: rnd(0.8, 1.8) * k,
              life: rnd(0.4, 0.9),
              age: 0,
              ph: 0,
            });
        }
      } else if (o.kind === 3) {
        o.vx *= Math.exp(-2.6 * dt);
        o.vy = o.vy * Math.exp(-2 * dt) - 8 * k * dt;
        o.x += o.vx * dt;
        o.y = Math.max(wl + o.r * 0.4, o.y + o.vy * dt);
        o.r += 9 * k * dt;
      } else if (o.kind === 1) {
        o.vx *= Math.exp(-2.2 * dt);
        o.x += o.vx * dt;
        o.r += 1.6 * k * dt;
      } else {
        o.vy += g * dt;
        o.vx *= Math.exp(-0.6 * dt);
        o.x += o.vx * dt;
        o.y += o.vy * dt;
        if (o.vy > 0 && o.y > wl) {
          o.age = o.life;
          if (Math.random() < 0.5)
            add({
              kind: 1,
              x: o.x,
              y: wl + rnd(-0.3, 0.9) * k,
              vx: 0,
              vy: 0,
              r: rnd(0.8, 2.0) * k,
              life: rnd(0.5, 1.1),
              age: 0,
              ph: 0,
            });
        }
      }
      if (o.age >= o.life) parts.splice(i, 1);
    }
    // Drawn like the water around the boat: a soft blue glow that fades with depth, thin wave lines, and
    // white foam with only a faint blue shadow.
    const wlC = dark ? [142, 193, 255] : [61, 124, 196];
    const seaC = dark ? [23, 58, 94] : [215, 229, 243];
    const white = dark ? [226, 238, 250] : [255, 255, 255];
    const dropC = dark ? white : [98, 150, 210];
    const rgba = (c, a) => 'rgba(' + c[0] + ',' + c[1] + ',' + c[2] + ',' + a.toFixed(3) + ')';
    // the waterline displacement the hull leaves behind it: transverse waves, strongest right behind the stern
    const wake = (x) => {
      if (W.amp < 0.01) return 0;
      const d = W.sx - x;
      if (d <= 0) return 0;
      const lam = (20 + 30 * W.lam) * k;
      const env = Math.exp(-d / (260 * k)) * Math.min(1, d / (10 * k));
      return W.amp * 4.2 * k * env * Math.sin((6.2832 * d) / lam - W.t * 1.4);
    };
    // --- behind the boat: the widened sea, a glow fading down, four thin lines
    sctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    sctx.clearRect(0, 0, cw, ch);
    const sa = rev;
    if (sa > 0.001) {
      sctx.globalCompositeOperation = 'source-over';
      const sg = sctx.createLinearGradient(0, wl, 0, wl + 66 * k);
      sg.addColorStop(0, rgba(seaC, 1));
      sg.addColorStop(0.6, rgba(seaC, 0.35));
      sg.addColorStop(1, rgba(seaC, 0));
      sctx.fillStyle = sg;
      sctx.fillRect(0, wl, cw, 66 * k);
      const line = (lam, amp, speed, off, width, alpha, wk) => {
        sctx.strokeStyle = rgba(wlC, alpha);
        sctx.lineWidth = width * k;
        sctx.lineCap = 'round';
        sctx.beginPath();
        for (let x = 0; x <= cw; x += 3) {
          const xu = (x - ox) / k;
          const y = wl + off * k + amp * k * Math.sin((6.2832 * (xu + speed * W.t)) / lam) + wake(x) * wk;
          if (x === 0) sctx.moveTo(x, y);
          else sctx.lineTo(x, y);
        }
        sctx.stroke();
      };
      line(32, 1.0, 12.8, 0, 1.1, 0.8, 1);
      line(20, 0.6, -5.7, 0.8, 0.8, 0.5, 0.8);
      line(48, 1.2, 10.7, -0.6, 0.7, 0.38, 0.9);
      line(16, 0.5, -5.3, 1.6, 0.6, 0.3, 0.6);
      // fade toward the stage edges, and in as the motor starts
      sctx.globalCompositeOperation = 'destination-in';
      const fg = sctx.createLinearGradient(0, 0, cw, 0);
      fg.addColorStop(0, 'rgba(0,0,0,0)');
      fg.addColorStop(0.1, rgba([0, 0, 0], sa));
      fg.addColorStop(0.9, rgba([0, 0, 0], sa));
      fg.addColorStop(1, 'rgba(0,0,0,0)');
      sctx.fillStyle = fg;
      sctx.fillRect(0, 0, cw, ch);
      sctx.globalCompositeOperation = 'source-over';
    }
    // --- in front of the boat: churned water and bubbles under the surface, foam on it, spray above it
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, cw, ch);
    const fade = (o, rise) => {
      const l = o.age / o.life;
      return l < rise ? l / rise : 1 - (l - rise) / (1 - rise);
    };
    ctx.save();
    ctx.beginPath();
    ctx.rect(0, wl + 0.6 * k, cw, ch);
    ctx.clip();
    for (const o of parts) {
      if (o.kind !== 3) continue;
      const a = fade(o, 0.15) * (dark ? 0.22 : 0.55);
      const cg = ctx.createRadialGradient(o.x, o.y, 0, o.x, o.y, o.r);
      cg.addColorStop(0, rgba(white, a));
      cg.addColorStop(1, rgba(white, 0));
      ctx.fillStyle = cg;
      ctx.fillRect(o.x - o.r, o.y - o.r, o.r * 2, o.r * 2);
    }
    ctx.lineWidth = Math.max(0.6, 0.6 * k);
    for (const o of parts) {
      if (o.kind !== 0) continue;
      const a = (1 - o.age / o.life) * 0.8;
      ctx.strokeStyle = rgba(dark ? white : wlC, a);
      ctx.beginPath();
      ctx.arc(o.x, o.y, Math.max(0.8, o.r), 0, 6.2832);
      ctx.stroke();
    }
    ctx.restore();
    for (const o of parts) {
      if (o.kind !== 1) continue;
      const a = fade(o, 0.1) * (dark ? 0.75 : 0.95);
      const fy = o.y + wake(o.x) * 0.6;
      const ry = Math.max(0.5 * k, o.r * 0.32);
      ctx.fillStyle = rgba(wlC, a * 0.3);
      ctx.beginPath();
      ctx.ellipse(o.x, fy + ry * 0.8, o.r, ry, 0, 0, 6.2832);
      ctx.fill();
      ctx.fillStyle = rgba(white, a);
      ctx.beginPath();
      ctx.ellipse(o.x, fy, o.r, ry, 0, 0, 6.2832);
      ctx.fill();
    }
    ctx.lineCap = 'round';
    for (const o of parts) {
      if (o.kind !== 2) continue;
      const a = Math.min(1, (wl - o.y) / (3 * k) + 0.4) * 0.8;
      ctx.strokeStyle = rgba(dropC, Math.max(0, a));
      ctx.lineWidth = o.r * 1.5;
      ctx.beginPath();
      ctx.moveTo(o.x, o.y);
      ctx.lineTo(o.x - o.vx * 0.012, o.y - o.vy * 0.012);
      ctx.stroke();
    }
  }

  // ---- The closing section: just the water and the boat ----
  // The water is a CSS glow under four thin wave lines (they pause while the section is offscreen, see
  // .is-offscreen in landing.css); the boat drifts along the surface and starts its motor when hovered or
  // tapped (uwBoatStep). It only runs while the section is on screen.
  underwater(now, dt, dark, reduced) {
    if (this._visible[IDS.waterSection] === false) return;
    this.uwBoatStep(dt, dark);
  }

  // The boat on the surface of the closing section drifts slowly to the right. Hovering it (or tapping it)
  // starts the motor: a burst from the propeller, the bow lifts, and it runs off the right edge with a white
  // wake, then coasts back in from the left and drifts again. Foam, spray and bubbles match the hero's water.
  uwBoatStep(dt, dark) {
    const el = document.getElementById(IDS.waterBoat);
    const cv = document.getElementById(IDS.waterWake);
    if (!el || !cv || !el.parentElement) return;
    const reduced = !!this.state.reduced;
    const W = el.parentElement.clientWidth || 1200;
    const B =
      this._uwb ||
      (this._uwb = {
        x: W * 0.32,
        v: 0,
        mode: 'drift',
        rev: 0,
        parts: [],
        bound: false,
        clear: true,
        last: null,
      });
    if (!B.bound) {
      B.bound = true;
      const go = () => {
        if (this.state.reduced) return;
        if (B.mode === 'drift' || B.mode === 'return') {
          B.mode = 'start';
          B.rev = 0;
          B.burst = true;
        }
      };
      el.addEventListener('pointerenter', go);
      el.addEventListener('click', go);
    }
    const vd = (W + 170) / 60;
    if (reduced) {
      B.mode = 'drift';
      B.parts.length = 0;
    } else if (B.mode === 'drift') {
      B.v = vd;
      B.x += vd * dt;
      if (B.x > W + 20) B.x = -170;
    } else if (B.mode === 'start') {
      B.rev += dt;
      B.v = vd;
      B.x += vd * dt;
      if (B.rev > 0.35) B.mode = 'run';
    } else if (B.mode === 'run') {
      B.v = Math.min(1500, B.v + (260 + B.v * 1.6) * dt);
      B.x += B.v * dt;
      if (B.x > W + 30) {
        B.mode = 'return';
        B.x = -190;
        B.v = 420;
        B.last = null;
      }
    } else if (B.mode === 'return') {
      B.v = Math.max(vd, B.v - 300 * dt);
      B.x += B.v * dt;
      if (B.v <= vd + 0.5) B.mode = 'drift';
    }
    el.style.transform = 'translateX(' + B.x.toFixed(1) + 'px)';
    const running = B.mode === 'start' || B.mode === 'run';
    if (el.classList.contains('running') !== running) el.classList.toggle('running', running);
    // the wash
    const parts = B.parts;
    const k = 0.75;
    const stern = [B.x + 13 * k, 14 + 110 * k];
    const prop = [B.x + 7.6 * k, 14 + 126 * k];
    const bow = [B.x + 172 * k, 14 + 108 * k];
    const wl = stern[1];
    const prev = B.last || stern;
    B.last = stern;
    const sp = this.clamp((B.v - vd) / 700);
    const rnd = (a, b) => a + Math.random() * (b - a);
    const count = (rate) => Math.floor(rate * dt + Math.random());
    const add = (o) => {
      if (parts.length < 900) parts.push(o);
    };
    const along = () => {
      const u = Math.random();
      return [prev[0] + (stern[0] - prev[0]) * u, u];
    };
    if (running && !reduced) {
      if (B.burst) {
        B.burst = false;
        for (let i = 0; i < 26; i++)
          add({
            kind: 0,
            x: prop[0] + rnd(-3, 3),
            y: prop[1] + rnd(-2, 2),
            vx: rnd(-60, 10),
            vy: rnd(-30, 30),
            r: rnd(1, 2.6),
            life: rnd(0.8, 1.6),
            age: 0,
            ph: rnd(0, 6),
          });
        for (let i = 0; i < 8; i++)
          add({
            kind: 1,
            x: stern[0] + rnd(-10, 2),
            y: wl + rnd(-0.5, 1),
            vx: rnd(-40, -5),
            r: rnd(2, 5),
            life: rnd(0.8, 1.5),
            age: 0,
          });
      }
      const back = stern[0] - prev[0];
      for (let i = count(30 + 380 * sp); i > 0; i--) {
        const a = along();
        add({
          kind: 0,
          x: a[0] - stern[0] + prop[0] + rnd(-2, 2),
          y: prop[1] + rnd(-3, 3),
          vx: -rnd(20, 60) - B.v * rnd(0.05, 0.2),
          vy: rnd(-20, 20),
          r: rnd(0.8, 2),
          life: rnd(0.5, 1.2),
          age: 0,
          ph: rnd(0, 6),
        });
      }
      for (let i = count(25 + 220 * sp); i > 0; i--) {
        const a = along();
        add({
          kind: 3,
          x: a[0] - stern[0] + prop[0] + rnd(-3, 3),
          y: prop[1] + rnd(-4, 1),
          vx: -rnd(10, 40) - B.v * rnd(0.02, 0.1),
          vy: rnd(-8, 2),
          r: rnd(3, 7) * (0.7 + sp * 0.6),
          life: rnd(0.6, 1.4),
          age: 0,
        });
      }
      for (let i = count(20 + 300 * sp); i > 0; i--) {
        const a = along();
        add({
          kind: 1,
          x: a[0] - rnd(0, 12),
          y: wl + rnd(-0.8, 1.4),
          vx: -rnd(5, 60) * (0.3 + sp),
          r: rnd(1.6, 4.6) * (0.7 + sp * 0.7),
          life: rnd(1.0, 2.4),
          age: 0,
        });
      }
      if (sp > 0.1)
        for (let i = count(130 * sp); i > 0; i--) {
          const a = along();
          add({
            kind: 2,
            x: a[0] - rnd(0, 6),
            y: wl - rnd(0, 2),
            vx: -Math.min(480, B.v * rnd(0.1, 0.35)),
            vy: -rnd(50, 160) * (0.35 + sp * 0.8),
            r: rnd(0.8, 1.8),
            life: 2.5,
            age: 0,
          });
        }
      if (sp > 0.3)
        for (let i = count(60 * sp); i > 0; i--)
          add({
            kind: 2,
            x: bow[0] + rnd(-6, 2),
            y: wl - rnd(0, 1.5),
            vx: rnd(0, 0.15) * B.v,
            vy: -rnd(25, 80) * sp,
            r: rnd(0.7, 1.4),
            life: 2.5,
            age: 0,
          });
    }
    if (!parts.length) {
      if (!B.clear) {
        const c0 = cv.getContext('2d');
        if (c0) c0.clearRect(0, 0, cv.width, cv.height);
        B.clear = true;
      }
      return;
    }
    B.clear = false;
    for (let i = parts.length - 1; i >= 0; i--) {
      const o = parts[i];
      o.age += dt;
      if (o.kind === 0) {
        o.vx *= Math.exp(-3.2 * dt);
        o.vy = o.vy * Math.exp(-2.4 * dt) - 50 * dt;
        o.x += (o.vx + Math.sin(o.age * 11 + o.ph) * 8) * dt;
        o.y += o.vy * dt;
        if (o.y < wl + 1.5) o.age = o.life;
      } else if (o.kind === 3) {
        o.vx *= Math.exp(-2.6 * dt);
        o.x += o.vx * dt;
        o.y = Math.max(wl + o.r * 0.4, o.y + o.vy * dt);
        o.r += 8 * dt;
      } else if (o.kind === 1) {
        o.vx *= Math.exp(-2.2 * dt);
        o.x += o.vx * dt;
        o.r += 1.4 * dt;
      } else {
        o.vy += 540 * dt;
        o.x += o.vx * dt;
        o.y += o.vy * dt;
        if (o.vy > 0 && o.y > wl) {
          o.age = o.life;
          if (Math.random() < 0.5)
            add({
              kind: 1,
              x: o.x,
              y: wl + rnd(-0.3, 0.8),
              vx: 0,
              r: rnd(1, 2.2),
              life: rnd(0.5, 1),
              age: 0,
            });
        }
      }
      if (o.age >= o.life) parts.splice(i, 1);
    }
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const cw = cv.clientWidth;
    const ch = cv.clientHeight;
    if (cv.width !== Math.round(cw * dpr) || cv.height !== Math.round(ch * dpr)) {
      cv.width = Math.round(cw * dpr);
      cv.height = Math.round(ch * dpr);
    }
    const ctx = cv.getContext('2d');
    if (!ctx) return;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, cw, ch);
    const wlC = dark ? '142,193,255' : '61,124,196';
    const white = dark ? '226,238,250' : '255,255,255';
    const dropC = dark ? white : '98,150,210';
    const fade = (o, rise) => {
      const l = o.age / o.life;
      return l < rise ? l / rise : 1 - (l - rise) / (1 - rise);
    };
    ctx.save();
    ctx.beginPath();
    ctx.rect(0, wl + 1, cw, ch);
    ctx.clip();
    parts.forEach((o) => {
      if (o.kind !== 3) return;
      const a = fade(o, 0.15) * (dark ? 0.22 : 0.5);
      const r = Math.max(1, o.r);
      const cg = ctx.createRadialGradient(o.x, o.y, 0, o.x, o.y, r);
      cg.addColorStop(0, 'rgba(' + white + ',' + a.toFixed(3) + ')');
      cg.addColorStop(1, 'rgba(' + white + ',0)');
      ctx.fillStyle = cg;
      ctx.fillRect(o.x - r, o.y - r, r * 2, r * 2);
    });
    ctx.lineWidth = 0.8;
    parts.forEach((o) => {
      if (o.kind !== 0) return;
      ctx.strokeStyle = 'rgba(' + (dark ? white : wlC) + ',' + ((1 - o.age / o.life) * 0.8).toFixed(3) + ')';
      ctx.beginPath();
      ctx.arc(o.x, o.y, Math.max(0.8, o.r), 0, 6.2832);
      ctx.stroke();
    });
    ctx.restore();
    parts.forEach((o) => {
      if (o.kind !== 1) return;
      const a = fade(o, 0.1) * (dark ? 0.75 : 0.95);
      const ry = Math.max(0.7, o.r * 0.34);
      ctx.fillStyle = 'rgba(' + wlC + ',' + (a * 0.3).toFixed(3) + ')';
      ctx.beginPath();
      ctx.ellipse(o.x, o.y + ry * 0.8, o.r, ry, 0, 0, 6.2832);
      ctx.fill();
      ctx.fillStyle = 'rgba(' + white + ',' + a.toFixed(3) + ')';
      ctx.beginPath();
      ctx.ellipse(o.x, o.y, o.r, ry, 0, 0, 6.2832);
      ctx.fill();
    });
    ctx.lineCap = 'round';
    parts.forEach((o) => {
      if (o.kind !== 2) return;
      ctx.strokeStyle = 'rgba(' + dropC + ',0.8)';
      ctx.lineWidth = o.r * 1.4;
      ctx.beginPath();
      ctx.moveTo(o.x, o.y);
      ctx.lineTo(o.x - o.vx * 0.012, o.y - o.vy * 0.012);
      ctx.stroke();
    });
  }

  // ---- Scroll story ----
  clamp(x) {
    return x < 0 ? 0 : x > 1 ? 1 : x;
  }
  seg(p, a, b) {
    return this.clamp((p - a) / (b - a));
  }
  lerp(a, b, t) {
    return a + (b - a) * t;
  }
  outBack(t) {
    const c1 = 1.5,
      c3 = c1 + 1;
    const u = t - 1;
    return 1 + c3 * u * u * u + c1 * u * u;
  }
  outCubic(t) {
    const u = 1 - t;
    return 1 - u * u * u;
  }
  inCubic(t) {
    return t * t * t;
  }
  level(pct) {
    if (pct >= 0.9) return { color: 'var(--crit)', word: 'Very tight' };
    if (pct >= 0.7) return { color: 'var(--warn)', word: 'Getting tight' };
    return { color: 'var(--text3)', word: 'Fine' };
  }
  /** The story's cast is ITEMS (story-script.ts); this is when card `i` starts to fall. */
  spawnAt(i) {
    return T.itemFirst + i * T.itemStep;
  }

  // ======== Physics mode: real bodies you can grab and throw (Matter.js, MIT) ========
  physInit() {
    const M = window.Matter;
    const desk = document.getElementById(IDS.desk);
    if (!M || !desk) return false;
    const engine = M.Engine.create({ positionIterations: 8, velocityIterations: 6 });
    engine.gravity.y = 1;
    engine.gravity.scale = 0.0011;
    this._P = {
      M: M,
      engine: engine,
      desk: desk,
      bodies: {},
      removed: {},
      anims: [],
      walls: [],
      w: 0,
      h: 0,
      mc: null,
      queue: [],
      cleanStart: 0,
      emptied: false,
      inTrash: 0,
      lastQ: 0,
    };
    this.physWalls();
    let fine = false;
    try {
      fine = window.matchMedia('(pointer: fine)').matches;
    } catch (e) {
      fine = false;
    }
    if (fine) {
      const mouse = M.Mouse.create(desk);
      // The page must keep scrolling over the desk, and touch stays with the browser.
      desk.removeEventListener('wheel', mouse.mousewheel);
      desk.removeEventListener('touchmove', mouse.mousemove);
      desk.removeEventListener('touchstart', mouse.mousedown);
      desk.removeEventListener('touchend', mouse.mouseup);
      this._upAnywhere = (ev) => {
        mouse.mouseup(ev);
      };
      window.addEventListener('mouseup', this._upAnywhere);
      const mc = M.MouseConstraint.create(engine, {
        mouse: mouse,
        constraint: { stiffness: 0.18, damping: 0.12, render: { visible: false } },
      });
      M.Composite.add(engine.world, mc);
      M.Events.on(mc, 'startdrag', () => {
        this._P.dragged = true;
      });
      M.Events.on(mc, 'enddrag', (ev) => {
        this.physRelease(ev.body);
      });
      this._P.mc = mc;
      this._P.mouse = mouse;
    }
    return true;
  }
  physWalls() {
    const P = this._P;
    const M = P.M;
    const w = P.desk.clientWidth;
    const h = P.desk.clientHeight;
    if (w === P.w && h === P.h) return;
    P.w = w;
    P.h = h;
    if (P.walls.length) M.Composite.remove(P.engine.world, P.walls);
    const floorY = h - 56;
    const opt = { isStatic: true, friction: 0.8, restitution: 0.1 };
    P.walls = [
      M.Bodies.rectangle(w / 2, floorY + 100, w * 3, 200, opt),
      M.Bodies.rectangle(-100, h / 2 - h, 200, h * 4, opt),
      M.Bodies.rectangle(w + 100, h / 2 - h, 200, h * 4, opt),
    ];
    M.Composite.add(P.engine.world, P.walls);
  }
  physRand(i, k) {
    const x = Math.sin(i * 12.9898 + k * 78.233) * 43758.5453;
    return x - Math.floor(x);
  }
  physSpawn(i) {
    const P = this._P;
    const M = P.M;
    const el = document.getElementById(chipId(i));
    if (!el) return;
    const bw = el.offsetWidth || 160;
    const bh = el.offsetHeight || 64;
    const margin = 12;
    const x = margin + bw / 2 + this.physRand(i, 1) * Math.max(10, P.w - bw - margin * 2);
    const y = -bh - this.physRand(i, 2) * 60;
    const body = M.Bodies.rectangle(x, y, bw, bh, {
      chamfer: { radius: 12 },
      restitution: 0.18,
      friction: 0.5,
      frictionAir: 0.014,
      density: 0.0018,
    });
    M.Body.setAngle(body, (this.physRand(i, 3) - 0.5) * 0.6);
    M.Body.setAngularVelocity(body, (this.physRand(i, 4) - 0.5) * 0.12);
    M.Body.setVelocity(body, { x: (this.physRand(i, 5) - 0.5) * 3, y: 2 });
    body.keelIdx = i;
    body.keelW = bw;
    body.keelH = bh;
    M.Composite.add(P.engine.world, body);
    P.bodies[i] = body;
    el.style.opacity = '1';
  }
  physTarget(id) {
    const P = this._P;
    const el = document.getElementById(id);
    if (!el) return { x: P.w - 60, y: 14 };
    const r = el.getBoundingClientRect();
    const d = P.desk.getBoundingClientRect();
    return { x: r.left - d.left + r.width / 2, y: r.top - d.top + r.height / 2 };
  }
  // Take a body out of the world and fly its card into the Keel icon (stopped) or the Trash (moved).
  physSuck(i, to, delay) {
    const P = this._P;
    const body = P.bodies[i];
    if (!body || P.removed[i]) return;
    P.removed[i] = 'going';
    const start = performance.now() + delay;
    P.anims.push({ i: i, to: to, start: start, dur: 620, from: null });
  }
  physRelease(body) {
    const P = this._P;
    if (!body || body.keelIdx === undefined) return;
    const i = body.keelIdx;
    const row = ITEMS[i];
    const t = this.physTarget(IDS.trash);
    const dx = body.position.x - t.x;
    const dy = body.position.y - t.y;
    if (Math.sqrt(dx * dx + dy * dy) > 90) return;
    if (row.group >= 0) {
      this.physSuck(i, IDS.trash, 0);
    } else {
      // Protected: Keel will not let you bin a working agent or an app in use.
      P.M.Body.setVelocity(body, { x: (dx >= 0 ? 1 : -1) * 6, y: -14 });
      P.bounced = { i: i, until: performance.now() + 1400 };
    }
  }
  physStartCleanup() {
    const P = this._P;
    if (!P || P.cleanStart) return;
    P.cleanStart = performance.now();
    const rows = ITEMS;
    const q = this.state.p || 0;
    if (q >= T.cleanStart)
      rows.forEach((row, i) => {
        if (!P.bodies[i]) this.physSpawn(i);
      });
    let delay = 380;
    [0, 1, 2].forEach((g) => {
      rows.forEach((row, i) => {
        if (row.group !== g || !P.bodies[i] || P.removed[i]) return;
        this.physSuck(i, g === 2 ? IDS.trash : IDS.icon, delay);
        delay += g === 2 ? 170 : 130;
      });
      delay += 260;
    });
    P.cleanEnd = P.cleanStart + delay + 700;
  }
  physReset() {
    const P = this._P;
    if (!P) return;
    const M = P.M;
    Object.keys(P.bodies).forEach((k) => {
      M.Composite.remove(P.engine.world, P.bodies[k]);
      const el = document.getElementById(chipId(k));
      if (el) {
        el.style.opacity = '0';
        el.style.transform = 'translate(-999px, -999px)';
      }
    });
    P.bodies = {};
    P.removed = {};
    P.anims = [];
    P.cleanStart = 0;
    P.cleanEnd = 0;
    P.emptied = false;
    P.inTrash = 0;
    P.bounced = null;
    P.dragged = false;
    P.lastT = 0;
    P.acc = 0;
    this.setState({ ph: null, blast: 0, hist: [] });
  }
  physStep(now, q) {
    const P = this._P;
    const M = P.M;
    const story = document.getElementById(IDS.story);
    if (story) {
      const r = story.getBoundingClientRect();
      if (r.bottom < 0 || r.top > (window.innerHeight || 900)) {
        P.lastT = 0;
        return;
      }
    }
    this.physWalls();
    const rows = ITEMS;
    // Scrolling back to the top starts the day again.
    if (q < T.deskReset) {
      P.hold = false;
      if (Object.keys(P.bodies).length) this.physReset();
    }
    if (P.hold) {
      P.lastT = 0;
      return;
    }
    rows.forEach((row, i) => {
      if (P.bodies[i] || q < this.spawnAt(i)) return;
      this.physSpawn(i);
      // Once Keel is on, anything new that lands and nobody uses is cleared too.
      if (P.cleanStart && row.group >= 0) this.physSuck(i, row.group === 2 ? IDS.trash : IDS.icon, 1100);
    });
    if (q >= T.cleanStart) this.physStartCleanup();
    if (q >= T.trashEmpty[0] && P.cleanStart && P.inTrash > 0 && !P.emptied) P.emptied = true;
    // Overlays own the clicks while they are up.
    if (P.mc) P.mc.collisionFilter.mask = q < T.deskLive[0] || q >= T.deskLive[1] ? 0 : 0xffffffff;
    // Fixed 60 Hz steps, so a 120 Hz screen does not run the world twice as fast.
    const elapsed = P.lastT ? Math.min(50, now - P.lastT) : 1000 / 60;
    P.lastT = now;
    P.acc = (P.acc || 0) + elapsed;
    while (P.acc >= 1000 / 60) {
      M.Engine.update(P.engine, 1000 / 60);
      P.acc -= 1000 / 60;
    }
    let gulpIcon = 0;
    let gulpTrash = 0;
    // Fly the cards that are leaving.
    P.anims = P.anims.filter((a) => {
      const el = document.getElementById(chipId(a.i));
      const body = P.bodies[a.i];
      if (now < a.start) return true;
      if (!a.from) {
        a.from = { x: body.position.x, y: body.position.y, r: body.angle };
        a.dest = this.physTarget(a.to);
        M.Composite.remove(P.engine.world, body);
      }
      const t = Math.min(1, (now - a.start) / a.dur);
      const e = this.inCubic(t);
      const cx = this.lerp(a.from.x, a.dest.x, e) + Math.sin(t * Math.PI) * (a.to === IDS.icon ? -80 : 60);
      const cy = this.lerp(a.from.y, a.dest.y, e) - Math.sin(t * Math.PI) * 60;
      const s = 1 - 0.88 * e;
      const r = a.from.r + e * Math.PI * 3;
      if (el) {
        el.style.transform =
          'translate(' +
          (cx - body.keelW / 2).toFixed(1) +
          'px,' +
          (cy - body.keelH / 2).toFixed(1) +
          'px) rotate(' +
          r.toFixed(3) +
          'rad) scale(' +
          s.toFixed(3) +
          ')';
        el.style.opacity = String(1 - this.seg(t, 0.75, 1));
        el.style.zIndex = '7';
      }
      if (t >= 1) {
        P.removed[a.i] = true;
        if (a.to === IDS.trash) {
          P.inTrash += 1;
          gulpTrash = 1;
        } else {
          gulpIcon = 1;
        }
        if (el) el.style.zIndex = '2';
        return false;
      }
      return true;
    });
    // Draw the bodies that are still on the desk.
    Object.keys(P.bodies).forEach((k) => {
      if (P.removed[k]) return;
      const b = P.bodies[k];
      const el = document.getElementById(chipId(k));
      if (!el) return;
      el.style.transform =
        'translate(' +
        (b.position.x - b.keelW / 2).toFixed(1) +
        'px,' +
        (b.position.y - b.keelH / 2).toFixed(1) +
        'px) rotate(' +
        b.angle.toFixed(3) +
        'rad)';
      if (b.position.y > P.h + 400) {
        M.Body.setPosition(b, { x: P.w / 2, y: -80 });
        M.Body.setVelocity(b, { x: 0, y: 0 });
      }
    });
    if (gulpIcon) P.gulpIconAt = now;
    if (gulpTrash) P.gulpTrashAt = now;
    // Numbers for the screen.
    let mem = 10.5;
    let wt = 0;
    let trash = 0;
    let spawned = 0;
    const groups = [
      [0, 0, 0],
      [0, 0, 0],
      [0, 0, 0],
    ];
    rows.forEach((row, i) => {
      if (!P.bodies[i]) return;
      spawned += 1;
      const gone = P.removed[i] === true;
      if (!gone) mem += row.mem;
      if (row.disk > 0) {
        if (!gone) wt += row.disk;
        else if (!P.emptied) trash += row.disk;
      }
      if (row.group >= 0) {
        groups[row.group][0] += 1;
        if (P.removed[i]) groups[row.group][1] += 1;
        if (gone) groups[row.group][2] += 1;
      }
    });
    const groupState = groups.map((g) =>
      g[0] === 0 ? (P.cleanStart ? 'Done' : 'Ready') : g[2] === g[0] ? 'Done' : g[1] > 0 ? 'Working…' : 'Ready',
    );
    const freedMem = rows.reduce((acc, row, i) => acc + (P.removed[i] === true ? row.mem : 0), 0);
    const freedDisk = rows.reduce((acc, row, i) => acc + (P.removed[i] === true ? row.disk : 0), 0);
    const blast = P.cleanStart ? this.clamp((now - P.cleanStart) / 420) : 0;
    const gi = P.gulpIconAt ? Math.max(0, 1 - (now - P.gulpIconAt) / 220) : 0;
    const gt = P.gulpTrashAt ? Math.max(0, 1 - (now - P.gulpTrashAt) / 220) : 0;
    const bounced = P.bounced && now < P.bounced.until ? P.bounced.i : -1;
    const ph = {
      mem: Math.round(mem * 100) / 100,
      wt: Math.round(wt * 10) / 10,
      trash: Math.round(trash * 10) / 10,
      spawned: spawned,
      groupState: groupState.join('|'),
      freedMem: Math.round(freedMem * 10) / 10,
      freedDisk: Math.round(freedDisk * 10) / 10,
      cleaning: P.cleanStart ? 1 : 0,
      emptied: P.emptied ? 1 : 0,
      dragged: P.dragged ? 1 : 0,
      bounced: bounced,
      gi: Math.round(gi * 10) / 10,
      gt: Math.round(gt * 10) / 10,
    };
    const old = this.state.ph;
    const changed = !old || Object.keys(ph).some((k) => ph[k] !== old[k]);
    const blastR = Math.round(blast * 20) / 20;
    if (changed || blastR !== this.state.blast) {
      const hist = (this.state.hist || []).slice(-80);
      if (!old || ph.mem !== old.mem) hist.push([q, ph.mem / 32]);
      this.setState({ ph: ph, blast: blastR, hist: q < T.deskReset ? [] : hist });
    }
  }

  // ======== The values the sections draw ========
  // Called on every state change (see use-scene.ts). Its return type is the contract with the sections:
  // `SceneVals` (./types.ts) is inferred from it, so a section that reads a key that is not here fails to
  // type-check. Values are strings ready for `style`, text, or small lists; the handlers are the class fields.
  renderVals() {
    const st = this.state;
    const q = typeof st.p === 'number' ? st.p : 0;
    const reduced = !!st.reduced;
    const narrow = !!st.narrow;
    const physics = !!st.physics && !reduced;
    const ph = st.ph || null;
    const pref = st.themePref || 'system';
    const cleaning = physics ? !!(ph && ph.cleaning) : q >= T.cleanStart;

    // Memory and disk now.
    let mem;
    let wtNow;
    let wtTrash;
    if (physics) {
      mem = ph ? ph.mem : 10.5;
      wtNow = ph ? ph.wt : 0;
      wtTrash = ph ? ph.trash : 0;
    } else {
      const m = this.model(q, narrow, reduced);
      mem = m.mem;
      wtNow = m.wtPresent;
      wtTrash = m.wtTrash;
    }
    const memTotal = 32;
    const memPct = mem / memTotal;
    const ml = this.level(memPct);
    const diskTotal = 256;
    const diskBaseSys = 98;
    const diskBaseDocs = 81;
    const disk = diskBaseSys + diskBaseDocs + wtNow + wtTrash;
    const dl = this.level(disk / diskTotal);

    // The alarm follows real memory pressure, and stops once Keel is at work.
    const alarm = cleaning ? 0 : this.clamp((memPct - 0.8) / 0.1);
    const tagT = Math.max(this.win(q, T.tags), cleaning ? 1 : 0);

    // Cards.
    let keepIndex = 0;
    const items = ITEMS.map((row, i) => {
      const kind = row.kind;
      const bouncedHere = physics && ph && ph.bounced === i;
      const tag = bouncedHere ? PROTECTED_TAG : ITEM_TAGS[kind];
      const size =
        row.disk > 0
          ? row.disk.toFixed(1) + ' GB'
          : row.mem >= 1
            ? row.mem.toFixed(1) + ' GB'
            : Math.round(row.mem * 1000) + ' MB';
      const jitterOn = !reduced && alarm > 0.5 && row.group >= 0;
      const base = {
        domId: chipId(i),
        name: row.name,
        sub: row.detail,
        badge: row.badge,
        size: size,
        tag: tag.text,
        tagColor: tag.color,
        tagOpacity: String(bouncedHere ? 1 : tagT),
        badgeBg: kind === 'agent' && tagT > 0.5 ? 'rgba(63,212,122,0.16)' : 'var(--raise2)',
        badgeFg: kind === 'agent' && tagT > 0.5 ? 'var(--good)' : 'var(--text2)',
        shadow:
          alarm > 0.5 && row.group >= 0
            ? '0 0 0 1px rgba(255,59,48,0.45), 0 8px 24px rgba(0,0,0,0.3)'
            : 'var(--shadow)',
        jitter: jitterOn ? 'keelJitter 0.18s ease-in-out ' + (-(i % 7) * 0.03).toFixed(2) + 's infinite' : 'none',
      };
      if (physics) {
        // Position and opacity belong to the physics loop; these stay constant so React never fights it.
        base.left = '0px';
        base.top = '0px';
        base.transform = 'translate(-999px, -999px)';
        base.opacity = '0';
        base.z = '2';
        return base;
      }
      const s = this.slot(i, narrow);
      const rot = (((i * 53) % 9) - 4) * 0.7;
      const fall = this.fallT(i, reduced, q);
      let top = this.lerp(-30, s.y, this.outBack(fall));
      let left = s.x;
      let angle = this.lerp(rot * 4, rot, this.outCubic(fall));
      let scale = 1;
      let opacity = fall > 0 ? Math.min(1, fall * 4) : 0;
      if (row.group >= 0) {
        const t = this.scatterT(i, row, narrow, reduced, q);
        const e = this.outCubic(t);
        const dx = s.x + 9 - 50;
        const dy = s.y + 6 - 34;
        const d = Math.max(4, Math.sqrt(dx * dx + dy * dy));
        left = left + (dx / d) * 75 * e;
        top = top + (dy / d) * 70 * e + 10 * e * e;
        angle = angle + (dx >= 0 ? 1 : -1) * 140 * e;
        scale = 1 - 0.25 * e;
        opacity = opacity * (1 - this.seg(t, 0.45, 1));
      } else {
        const settle = reduced ? (q >= T.settle[0] ? 1 : 0) : this.outCubic(this.win(q, T.settle));
        const fx = narrow ? 1.1 + (keepIndex % 3) * s.colW : 1.1 + keepIndex * s.colW;
        const fy = narrow ? 74 - Math.floor(keepIndex / 3) * s.rowH : 74;
        left = this.lerp(left, fx, settle);
        top = this.lerp(top, fy, settle);
        angle = this.lerp(angle, 0, settle);
        keepIndex += 1;
      }
      base.left = left.toFixed(2) + '%';
      base.top = top.toFixed(2) + '%';
      base.transform = 'rotate(' + angle.toFixed(2) + 'deg) scale(' + scale.toFixed(3) + ')';
      base.opacity = opacity.toFixed(3);
      base.z = '2';
      return base;
    });

    // Memory pressure over the day.
    let line = '';
    let area = '';
    const graphFrom = T.graph[0];
    const graphTo = T.graph[1];
    const toX = (qq) => Math.max(0, Math.min(300, ((qq - graphFrom) / (graphTo - graphFrom)) * 300));
    if (physics) {
      const hist = (st.hist || []).filter((h) => h[0] >= T.deskReset && h[0] <= q + 0.001);
      const pts = [[graphFrom, 10.5 / 32]].concat(hist).concat([[Math.max(graphFrom, Math.min(q, graphTo)), memPct]]);
      let lastX = 0;
      pts.forEach((pt, k) => {
        const x = toX(pt[0]);
        const y = 56 - Math.min(1, pt[1]) * 56;
        line += (k === 0 ? 'M' : 'L') + x.toFixed(1) + ' ' + y.toFixed(1) + ' ';
        lastX = x;
      });
      area = line + 'L' + lastX.toFixed(1) + ' 56 L0 56 Z';
    } else {
      const N = 56;
      const span = Math.max(0, Math.min(q, graphTo) - graphFrom);
      let lastX = 0;
      for (let k = 0; k <= N; k++) {
        const qk = graphFrom + span * (k / N);
        const mk = this.model(qk, narrow, reduced).mem / memTotal;
        const x = toX(qk);
        const y = 56 - Math.min(1, mk) * 56;
        line += (k === 0 ? 'M' : 'L') + x.toFixed(1) + ' ' + y.toFixed(1) + ' ';
        lastX = x;
      }
      area = line + 'L' + lastX.toFixed(1) + ' 56 L0 56 Z';
    }

    // The terminal: zsh with Claude Code and Codex, typed as you scroll.
    const shownLines = TERMINAL.filter((l) => q >= l.at).slice(-18);
    const failed = q >= T.forceQuit && q < T.rerun;
    const lines = shownLines.map((l, idx) => {
      const isLast = idx === shownLines.length - 1;
      const isPrompt = l.kind === 'prompt';
      let text = l.text;
      let cursor = 0;
      if (isPrompt) {
        const t = reduced ? 1 : this.seg(q, l.at, l.at + 0.014);
        text = l.text.slice(0, Math.max(1, Math.round(l.text.length * t)));
        cursor = isLast ? 1 : 0;
      }
      const age = shownLines.length - 1 - idx;
      return {
        text: text,
        color: TERM_COLORS[l.kind],
        cursor: String(cursor),
        path: isPrompt ? '~/code/orbit ' : '',
        branch: isPrompt ? 'main ' : '',
        caret: isPrompt ? '❯ ' : '',
        caretColor: failed && idx > 0 ? '#FF6B5E' : '#3FD47A',
        gap: isPrompt && idx > 0 ? '8px' : '0px',
        opacity: String(Math.max(0.5, 1 - age * 0.035)),
      };
    });
    if (lines.length === 1)
      lines.push({
        text: '',
        color: TERM_COLORS.prompt,
        cursor: '1',
        path: '~/code/orbit ',
        branch: 'main ',
        caret: '❯ ',
        caretColor: '#3FD47A',
        gap: '8px',
        opacity: '1',
      });

    // Alerts pile up; the moment Keel starts they are blown away.
    const blast = physics ? st.blast || 0 : reduced ? (q >= T.blast[0] ? 1 : 0) : this.outCubic(this.win(q, T.blast));
    const notes = NOTES.map((n, idx) => {
      const tin = reduced ? (q >= n.at ? 1 : 0) : this.outCubic(this.seg(q, n.at, n.at + 0.02));
      return {
        title: n.title,
        body: n.body,
        dot: n.dot,
        top: 40 + idx * 76 + 'px',
        dx: ((1 - tin) * 110 + blast * (90 + idx * 15)).toFixed(1) + '%',
        dy: (-blast * (30 + idx * 20)).toFixed(0) + 'px',
        rot: (blast * (10 + idx * 6)).toFixed(1) + 'deg',
        opacity: String(Math.min(tin, 1 - blast)),
      };
    });
    const modalIn = reduced
      ? q >= T.forceQuit
        ? 1
        : 0
      : this.outCubic(this.seg(q, T.forceQuit, T.forceQuit + T.forceQuitIn));

    // Keel opens from its menu bar icon, like the real app.
    const open = physics
      ? Math.max(this.win(q, T.panelOpen), cleaning ? 1 : 0)
      : reduced
        ? q >= T.panelOpen[0]
          ? 1
          : 0
        : this.win(q, T.panelOpen);
    const openE = this.outBack(open);
    const panelY = this.lerp(-4, 6, openE);

    let groupState;
    if (physics) {
      groupState = (ph && ph.groupState ? ph.groupState : 'Ready|Ready|Ready').split('|');
    } else {
      groupState = [0, 1, 2].map((g) => {
        const w = T.groups[g];
        return q >= w[1] ? 'Done' : q >= w[0] ? 'Working…' : 'Ready';
      });
    }
    const actions = ACTIONS.map((label, g) => {
      const s = groupState[g];
      const done = s === 'Done';
      const working = s === 'Working…';
      return {
        label: label,
        state: s,
        stateColor: done ? 'var(--a-goodText)' : working ? 'var(--a-primaryLabel)' : 'var(--a-text3)',
        bg: working ? 'var(--a-primary)' : 'var(--a-raise)',
        fg: done ? 'var(--a-text3)' : working ? 'var(--a-primaryLabel)' : 'var(--a-text)',
      };
    });
    const freedMem = physics ? (ph ? ph.freedMem : 0) : cleaning ? Math.min(12, mem < 29.3 ? 29.4 - mem : 0) : 0;
    const freedDisk = physics ? (ph ? ph.freedDisk : 0) : q >= T.worktreesTrashed ? 52 : 0;
    const freedText = freedMem + freedDisk > 0.05 ? 'Freed ' + (freedMem + freedDisk).toFixed(1) + ' GB' : '';

    const awakeOn = cleaning || q >= T.awake;
    // The menu bar clock: 09:41 when the day starts, 16:40 when Keel opens, a few minutes more after.
    const dayProgress = this.clamp((q - T.dayStart) / (T.panelOpen[0] - T.dayStart));
    const day =
      9 * 60 +
      41 +
      Math.round(dayProgress * (16 * 60 + 40 - (9 * 60 + 41))) +
      Math.round(this.seg(q, T.panelOpen[0], 1) * 12);
    const hh = Math.floor(day / 60);
    const mm = day % 60;
    const clock = (hh < 10 ? '0' : '') + hh + ':' + (mm < 10 ? '0' : '') + mm;

    // The headline over the stage: one caption at a time, the one whose [from, to) holds `q`; between two
    // captions, half way between their indexes (the one before has left, the next has not come). The swap is a
    // short transition on the clock (landing.css, .sh-cap), not scrubbed by the scroll, so a headline is never
    // left half faded when the scroll stops.
    const captions = CAPTIONS.map((c, ci) => {
      if (ci !== FIRE_CAPTION) return { text: c.text, aside: c.aside };
      if (physics && cleaning) return { text: FIRE_CAPTION_CLEANING.text, aside: FIRE_CAPTION_CLEANING.aside };
      return { text: c.text, aside: physics ? FIRE_ASIDE.physics : FIRE_ASIDE.scroll };
    });
    const capNow = CAPTIONS.findIndex((c) => q >= c.from && q < c.to);
    const capNext = CAPTIONS.findIndex((c) => c.from > q);
    const caption = capNow >= 0 ? capNow : (capNext >= 0 ? capNext : CAPTIONS.length) - 0.5;

    const hero = reduced ? (q < T.heroGoneReduced ? 1 : 0) : 1 - this.win(q, T.heroFade);
    // The boat starts its motor as soon as the page scrolls, then speeds off to the right.
    const rev = this.win(q, T.boatMotor);
    const go = this.win(q, T.boatLeaves);
    const goE = go * go * go;
    const boatX = reduced ? (q > T.boatLeaves[0] ? 1400 : 0) : goE * 1400;
    const boatLift = reduced ? 0 : -Math.min(1, go * 3) * 2.6 * (1 - this.win(q, T.boatSettles));
    const cta = reduced ? (q >= T.ctaReduced ? 1 : 0) : this.outCubic(this.win(q, T.cta));
    const inTrash = physics ? (ph ? ph.trash : 0) : q >= T.worktreesTrashed && q < T.trashEmpty[0] ? 52 : 0;
    const emptied = physics ? !!(ph && ph.emptied) : q >= T.trashEmpty[0];
    const tip = inTrash > 0.05 ? 1 : emptied ? 1 - this.win(q, T.trashTip) : 0;
    const gb = (v) => (v >= 10 ? Math.round(v) : v.toFixed(1)) + ' GB';
    const pct = (v) => ((v / diskTotal) * 100).toFixed(2) + '%';
    const hintKeel = physics && !cleaning && alarm > 0.6 ? 1 : 0;
    const dragHint = physics && !cleaning && q > T.dragHint[0] && q < T.dragHint[1] && !(ph && ph.dragged) ? 1 : 0;
    // The scrims follow the page colour, so they are right before the scene has read the theme.
    const scrim = (alpha) => 'color-mix(in srgb, var(--bg) ' + (alpha * 100).toFixed(1) + '%, transparent)';

    return {
      downloadHref: site.downloadUrl,
      // The header (SiteHeader.tsx, landing.css): its capsule shows once the page has scrolled, and it is as wide
      // as the story's column while the story is on screen, then as wide as the page's column below it.
      hdrRaised: st.scrolled ? 'true' : 'false',
      hdrCol: !st.navAt && q < 1 ? 'story' : 'page',
      // `as const`: React's types want exactly 'true' | 'false' for aria-current and aria-expanded, not any string.
      nav_features: st.navAt === 'features' ? ('true' as const) : ('false' as const),
      nav_privacy: st.navAt === 'privacy' ? ('true' as const) : ('false' as const),
      nav_download: st.navAt === 'download' ? ('true' as const) : ('false' as const),
      nav_faq: st.navAt === 'faq' ? ('true' as const) : ('false' as const),
      menuOpen: st.menuOpen ? ('true' as const) : ('false' as const),
      menuDisplay: st.menuOpen ? 'block' : 'none',
      toggleMenu: this.toggleMenu,
      closeMenu: this.closeMenu,
      cycleTheme: this.cycleTheme,
      themeAuto: pref === 'system' ? 'block' : 'none',
      themeLight: pref === 'light' ? 'block' : 'none',
      themeDark: pref === 'dark' ? 'block' : 'none',
      themeTitle: pref === 'system' ? 'Theme: Auto' : pref === 'light' ? 'Theme: Light' : 'Theme: Dark',
      themeLabel:
        pref === 'system'
          ? 'Theme: matches your Mac. Switch to light'
          : pref === 'light'
            ? 'Theme: light. Switch to dark'
            : 'Theme: dark. Switch to match your Mac',
      runKeel: this.runKeel,
      emptyTrash: this.emptyTrash,
      replay: this.replay,
      // The stage's size is CSS (landing.css: --stageH, --storyH), so the layout is right before any script runs.
      storyHeight: 'var(--storyH)',
      stageHeight: 'var(--stageH)',
      chipWidth: physics ? (narrow ? '132px' : '172px') : narrow ? '31%' : '17.8%',
      deskCursor: physics && !narrow ? 'grab' : 'default',
      captions: captions,
      caption: caption,
      lines: lines,
      items: items,
      notes: notes,
      actions: actions,
      freedText: freedText,
      alarm: alarm.toFixed(3),
      alarmAnim: !reduced && alarm > 0.05 ? 'keelAlarm 1s ease-in-out infinite' : 'none',
      shakeAnim: reduced
        ? 'none'
        : alarm > 0.65
          ? 'keelShake 0.12s linear infinite'
          : alarm > 0.25
            ? 'keelShakeSoft 0.18s linear infinite'
            : 'none',
      alarmPill: String(this.clamp((alarm - 0.4) / 0.3)),
      modalOpacity: String(Math.min(modalIn, 1 - blast)),
      modalDy: (-blast * 160).toFixed(0) + 'px',
      modalScale: (this.lerp(0.92, 1, modalIn) * (1 - 0.25 * blast)).toFixed(3),
      modalRot: (-blast * 14).toFixed(1) + 'deg',
      keelIconBg: open > 0.5 ? 'var(--raise2)' : 'transparent',
      keelIconRing: hintKeel ? '0 0 0 2px var(--text)' : 'none',
      keelGulp: (1 + (physics && ph ? ph.gi : 0) * 0.35).toFixed(2),
      // The story header (StoryHead.tsx): which chapter (0-3; 0 also before the day starts), how far through
      // the four chapters (0..1, the progress line), and the chapter furniture's opacity (it waits for the hero).
      chapter: T.chapters.slice(1, 4).filter((c) => q >= c).length,
      storyFill: this.seg(q, T.chapters[0], T.chapters[4]).toFixed(4),
      progOpacity: String(1 - hero),
      boatDrive:
        'translate(' +
        boatX.toFixed(1) +
        'px, ' +
        (-Math.min(1, go * 4) * 1.8).toFixed(2) +
        'px) rotate(' +
        boatLift.toFixed(2) +
        'deg)',
      boatRev: !reduced && rev > 0 && go < 0.3 ? 'hbRev 0.09s linear infinite' : 'none',
      seaPatch: String(reduced ? 1 : 1 - rev),
      propAnim: !reduced && rev > 0 && boatX < 1350 ? 'hbProp 0.07s linear infinite' : 'none',
      rippleOpacity: String(1 - Math.min(1, rev + go * 3)),
      // the little battery and wifi readouts in the menu bar drift as the day goes on
      menuC: ' ' + Math.round(Math.min(99, 38 + dayProgress * 46)) + '%',
      menuX: ' ' + Math.round(Math.min(99, 14 + this.clamp((q - 0.1) / 0.5) * 22)) + '%',
      pillText: hintKeel ? (narrow ? 'Tap Keel →' : 'Memory critical · click Keel →') : 'Memory critical',
      dragHint: String(dragHint),
      panelOpacity: String(this.clamp(open * 1.5)),
      // The panel (330 px wide, centred here) hangs under the menu bar icon, but never past the desk's right
      // edge: on a narrow desk (1024 px windows) its centre stays 165 px + 12 px from the edge.
      panelX: narrow ? '50%' : 'min(78%, calc(100% - 177px))',
      panelY: panelY.toFixed(2) + '%',
      panelScale: this.lerp(0.94, 1, this.outCubic(open)).toFixed(3),
      memColor: ml.color,
      memWord: ml.word,
      memWordLower: ml.word.toLowerCase(),
      memText: mem.toFixed(1) + ' of ' + memTotal + ' GB',
      memLine: line,
      memArea: area,
      diskColor: dl.color,
      diskWord: dl.word,
      diskText: Math.round(disk) + ' of ' + diskTotal + ' GB',
      segSys: pct(diskBaseSys),
      segDocs: pct(diskBaseDocs),
      segWt: pct(wtNow),
      segTrash: pct(wtTrash),
      wtText: wtNow + wtTrash > 0.05 ? gb(wtNow + wtTrash) + (wtTrash > 0.5 ? ' (in Trash)' : '') : '0 GB',
      freeText: gb(diskTotal - disk),
      awakeWord: awakeOn ? 'On' : 'Off',
      awakeBg: awakeOn ? 'var(--a-good)' : 'var(--a-raise3)',
      awakeJustify: awakeOn ? 'flex-end' : 'flex-start',
      trashFull: String(inTrash > 0.05 ? 1 : 0),
      trashTip: tip.toFixed(3),
      trashText:
        inTrash > 0.05
          ? physics
            ? 'In Trash · ' + gb(inTrash) + ' · click to empty'
            : 'In Trash · 52 GB'
          : 'Trash emptied',
      trashLabel: inTrash > 0.05 ? 'Empty the Trash' : 'Trash',
      trashLift: (physics ? 0 : -Math.sin(Math.PI * this.win(q, T.trashLift)) * 8).toFixed(1) + 'px',
      trashGulp: (1 + (physics && ph ? ph.gt : 0) * 0.3).toFixed(2),
      clock: clock,
      heroOpacity: hero.toFixed(3),
      heroScrim: scrim(0.55 * hero),
      heroPointer: hero > 0.5 ? ('auto' as const) : ('none' as const),
      ctaOpacity: cta.toFixed(3),
      ctaScrim: scrim(cta * 0.72),
      ctaBlur: (cta * 14).toFixed(1) + 'px',
      ctaPointer: cta > 0.5 ? ('auto' as const) : ('none' as const),
    };
  }

  // ======== Scroll-only mode (no physics: reduced motion, touch-free browsers, or before Matter.js loads) ========
  slot(i, narrow) {
    const cols = narrow ? [1, 0, 2] : [2, 0, 4, 1, 3];
    const nc = cols.length;
    const colW = narrow ? 32.6 : 19.7;
    const rowH = narrow ? 10.4 : 14.2;
    const col = cols[i % nc];
    const r = Math.floor(i / nc);
    const jitter = (((i * 37) % 5) - 2) * 0.25;
    return { x: 1.1 + col * colW + jitter, y: 74 - r * rowH, colW: colW, rowH: rowH };
  }
  scatterT(i, row, narrow, reduced, q) {
    if (row.group < 0) return 0;
    const s = this.slot(i, narrow);
    const dx = s.x + 9 - 50;
    const dy = s.y + 6 - 34;
    const d = Math.sqrt(dx * dx + dy * dy);
    const w = T.groups[row.group];
    const a = w[0] + (d / 90) * (w[1] - w[0]) * 0.6;
    const t = this.seg(q, a, a + (w[1] - w[0]) * 0.55);
    return reduced ? (t > 0 ? 1 : 0) : t;
  }
  fallT(i, reduced, q) {
    const start = this.spawnAt(i);
    const t = this.seg(q, start, start + T.itemFall);
    return reduced ? (t > 0 ? 1 : 0) : t;
  }
  model(q, narrow, reduced) {
    let mem = 10.5;
    let wtPresent = 0;
    let wtTrash = 0;
    ITEMS.forEach((row, i) => {
      const f = this.outCubic(this.fallT(i, reduced, q));
      const sc = this.scatterT(i, row, narrow, reduced, q);
      mem += row.mem * f * (1 - sc);
      wtPresent += row.disk * f * (1 - sc);
      wtTrash += row.disk * f * sc;
    });
    const emptied = reduced ? (q >= T.trashEmpty[0] ? 1 : 0) : this.win(q, T.trashEmpty);
    wtTrash = wtTrash * (1 - emptied);
    return { mem: mem, wtPresent: wtPresent, wtTrash: wtTrash };
  }
}
