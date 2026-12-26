// Minimal WebGPU + Carafe FrameBuffers HUD Overlay + WebAudio Host (`host/orrery_web.js`).
// Zero game logic, zero UI layout logic:
//   - Mounts `three.sdr`'s WebGPU bridge (`ThreeWebGpuHost`) onto `<canvas id="viewport">`.
//   - Renders pure-Sidra `carafe.paint.FrameBuffers` (`OP_QUAD`, `OP_TEXT`, `OP_LINE`) transparently
//     onto `<canvas id="hud">` at native HiDPI resolution.
//   - Connects `host/audio_web.js` WebAudio to Phase 2 `orrery.view.audio`.
//   - Forwards real-time `keydown` / `keyup` / pointer events into pure-Sidra `orrery.view.input`.

import { ThreeWebGpuHost } from "./three.js";
import { createWebAudioHost } from "./audio_web.js";

const SANS_FONT = '"Inter", -apple-system, BlinkMacSystemFont, "SF Pro Text", system-ui, sans-serif';
const MONO_FONT = 'ui-monospace, "SF Mono", SFMono-Regular, Menlo, Consolas, monospace';

function makeFontCss(familyId, sizePx, weight) {
  const w = weight >= 700 ? "700" : weight >= 600 ? "600" : "400";
  const fam = familyId === 1 ? MONO_FONT : SANS_FONT;
  return `${w} ${Math.max(6, sizePx)}px ${fam}`;
}

function roundRectPath(ctx, x, y, w, h, r) {
  const cr = Math.max(0, Math.min(r, Math.min(w, h) * 0.5));
  ctx.beginPath();
  if (cr <= 0.25) {
    ctx.rect(x, y, w, h);
  } else {
    ctx.roundRect(x, y, w, h, cr);
  }
}

export async function mountOrreryWeb({ viewportCanvas, hudCanvas, wasmModuleUrl, wasmUrl = null }) {
  if (!navigator.gpu) throw new Error("WebGPU is not available in this browser.");
  const adapter = await navigator.gpu.requestAdapter({ powerPreference: "high-performance" })
    || await navigator.gpu.requestAdapter();
  if (!adapter) throw new Error("Failed to acquire WebGPU adapter.");
  const device = await adapter.requestDevice();

  const resolvedWasmUrl = wasmUrl
    ? new URL(wasmUrl, window.location.href).href
    : new URL(wasmModuleUrl.replace(/\.mjs(\?.*)?$/, ".wasm$1"), window.location.href).href;

  const [glue, wasmResp] = await Promise.all([
    import(wasmModuleUrl),
    fetch(resolvedWasmUrl),
  ]);
  const wasmBytes = await wasmResp.arrayBuffer();
  const wasmModule = await WebAssembly.compile(wasmBytes);

  const hudCtx = hudCanvas.getContext("2d");
  const audio = createWebAudioHost();

  const syncDims = () => {
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const rect = viewportCanvas.getBoundingClientRect();
    const cssW = Math.max(1, rect.width || window.innerWidth);
    const cssH = Math.max(1, rect.height || window.innerHeight);
    viewportCanvas.width = Math.round(cssW * dpr);
    viewportCanvas.height = Math.round(cssH * dpr);
    hudCanvas.width = Math.round(cssW * dpr);
    hudCanvas.height = Math.round(cssH * dpr);
    return [cssW, cssH, dpr];
  };

  let [cssW, cssH, dpr] = syncDims();
  const webgpuCtx = viewportCanvas.getContext("webgpu");
  const format = navigator.gpu.getPreferredCanvasFormat();
  webgpuCtx.configure({ device, format, alphaMode: "premultiplied" });

  const threeHost = new ThreeWebGpuHost(device, webgpuCtx, format, viewportCanvas, null);

  function readArrayI32(arr, n) {
    const out = new Int32Array(n);
    if (ArrayBuffer.isView(arr) || Array.isArray(arr)) {
      for (let i = 0; i < n; i++) out[i] = arr[i] | 0;
    }
    return out;
  }

  function readArrayF32(arr, n) {
    const out = new Float32Array(n);
    if (ArrayBuffer.isView(arr) || Array.isArray(arr)) {
      for (let i = 0; i < n; i++) out[i] = +arr[i];
    }
    return out;
  }

  function paintHud(ops, opCount, f32s, f32Count, i32s, i32Count, strs, strCount) {
    hudCtx.save();
    hudCtx.setTransform(dpr, 0, 0, dpr, 0, 0);
    hudCtx.clearRect(0, 0, cssW, cssH);
    let fi = 0, ii = 0;
    for (let oi = 0; oi < opCount; oi++) {
      const op = ops[oi];
      if (op === 1) {
        if (fi + 22 > f32Count) break;
        const x = f32s[fi], y = f32s[fi + 1], w = f32s[fi + 2], h = f32s[fi + 3];
        const r = Math.round(f32s[fi + 4] * 255), g = Math.round(f32s[fi + 5] * 255);
        const b = Math.round(f32s[fi + 6] * 255), a = f32s[fi + 7];
        const br = Math.round(f32s[fi + 8] * 255), bg = Math.round(f32s[fi + 9] * 255);
        const bb = Math.round(f32s[fi + 10] * 255), ba = f32s[fi + 11];
        const bw = Math.max(f32s[fi + 12], f32s[fi + 13], f32s[fi + 14], f32s[fi + 15]);
        const rad = f32s[fi + 16];
        const flags = f32s[fi + 17];
        const cx = f32s[fi + 18], cy = f32s[fi + 19], cw = f32s[fi + 20], ch = f32s[fi + 21];
        fi += 22;
        if (flags < -2.5 || w <= 0 || h <= 0) continue;
        hudCtx.save();
        if (cw > 0 && ch > 0) {
          hudCtx.beginPath(); hudCtx.rect(cx, cy, cw, ch); hudCtx.clip();
        }
        if (a > 0.002) {
          hudCtx.fillStyle = `rgba(${r},${g},${b},${a})`;
          roundRectPath(hudCtx, x, y, w, h, rad);
          hudCtx.fill();
        }
        if (bw > 0.05 && ba > 0.002) {
          hudCtx.strokeStyle = `rgba(${br},${bg},${bb},${ba})`;
          hudCtx.lineWidth = bw;
          roundRectPath(hudCtx, x + bw * 0.5, y + bw * 0.5, Math.max(0, w - bw), Math.max(0, h - bw), Math.max(0, rad - bw * 0.5));
          hudCtx.stroke();
        }
        hudCtx.restore();
      } else if (op === 2) {
        if (fi + 12 > f32Count || ii + 3 > i32Count) break;
        const x = f32s[fi], y = f32s[fi + 1], sc = f32s[fi + 2], sz = f32s[fi + 3];
        const r = Math.round(f32s[fi + 4] * 255), g = Math.round(f32s[fi + 5] * 255);
        const b = Math.round(f32s[fi + 6] * 255), a = f32s[fi + 7];
        const cx = f32s[fi + 8], cy = f32s[fi + 9], cw = f32s[fi + 10], ch = f32s[fi + 11];
        const sIdx = i32s[ii], fam = i32s[ii + 1], wt = i32s[ii + 2];
        fi += 12; ii += 3;
        if (sIdx < 0 || sIdx >= strCount || a <= 0.002) continue;
        const txt = strs[sIdx] || "";
        if (!txt) continue;
        hudCtx.save();
        if (cw > 0 && ch > 0) {
          hudCtx.beginPath(); hudCtx.rect(cx, cy, cw, ch); hudCtx.clip();
        }
        hudCtx.font = makeFontCss(fam, sz * (sc > 0.05 ? sc : 1), wt);
        hudCtx.fillStyle = `rgba(${r},${g},${b},${a})`;
        hudCtx.textBaseline = "top";
        hudCtx.fillText(txt, x, y + 1);
        hudCtx.restore();
      } else if (op === 3) {
        if (fi + 13 > f32Count) break;
        const x1 = f32s[fi], y1 = f32s[fi + 1], x2 = f32s[fi + 2], y2 = f32s[fi + 3];
        const thick = f32s[fi + 4];
        const r = Math.round(f32s[fi + 5] * 255), g = Math.round(f32s[fi + 6] * 255);
        const b = Math.round(f32s[fi + 7] * 255), a = f32s[fi + 8];
        fi += 13;
        hudCtx.save();
        hudCtx.strokeStyle = `rgba(${r},${g},${b},${a})`;
        hudCtx.lineWidth = Math.max(0.5, thick);
        hudCtx.beginPath(); hudCtx.moveTo(x1, y1); hudCtx.lineTo(x2, y2); hudCtx.stroke();
        hudCtx.restore();
      } else if (op === 4) { fi += 14; ii += 1; }
      else if (op === 5) { ii += 4; }
      else if (op === 6) { fi += 20; ii += 6; }
      else if (op === 7) { fi += 13; ii += 2; }
    }
    hudCtx.restore();
  }

  const orreryEnv = {
    ...threeHost.makeEnvImports(),
    orrery_web_measure_text(text, familyId, sizePx, weight) {
      hudCtx.font = makeFontCss(familyId | 0, sizePx, weight | 0);
      return hudCtx.measureText(String(text || "")).width;
    },
    orrery_web_hud_present(ops, opCount, f32s, f32Count, i32s, i32Count, strs, strCount) {
      paintHud(
        readArrayI32(ops, opCount | 0), opCount | 0,
        readArrayF32(f32s, f32Count | 0), f32Count | 0,
        readArrayI32(i32s, i32Count | 0), i32Count | 0,
        Array.isArray(strs) ? strs : [], strCount | 0
      );
    },
    orrery_web_audio_play(clip, gain, pitch, pan) {
      audio.onPlay({ clip, effectiveGain: gain, pitch, pan, dropped: false });
    },
    orrery_web_audio_set_master(v) { audio.onSetMaster(v); },
    orrery_web_audio_stop() { audio.onStopAll(); },
  };

  await glue.instantiate(wasmModule, { env: orreryEnv });
  threeHost.asyncInit = true;
  glue.orrery_web_init(cssW, cssH);
  await threeHost.finishAsyncInit();

  const onResize = () => {
    [cssW, cssH, dpr] = syncDims();
    glue.orrery_web_resize(cssW, cssH);
  };
  const onKeyDown = (e) => {
    if ([" ", "ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight", "Tab"].includes(e.key)) e.preventDefault();
    glue.orrery_web_key_down(e.key);
  };
  const onKeyUp = (e) => glue.orrery_web_key_up(e.key);
  const pos = (e) => {
    const r = viewportCanvas.getBoundingClientRect();
    return [e.clientX - r.left, e.clientY - r.top];
  };
  const onMove = (e) => { const [x, y] = pos(e); glue.orrery_web_pointer_move(x, y); };
  const onDown = (e) => { const [x, y] = pos(e); glue.orrery_web_pointer_down(x, y, e.button | 0); };
  const onUp = (e) => { const [x, y] = pos(e); glue.orrery_web_pointer_up(x, y, e.button | 0); };
  const prevent = (e) => e.preventDefault();

  window.addEventListener("resize", onResize);
  window.addEventListener("keydown", onKeyDown);
  window.addEventListener("keyup", onKeyUp);
  window.addEventListener("pointermove", onMove);
  window.addEventListener("pointerdown", onDown);
  window.addEventListener("pointerup", onUp);
  viewportCanvas.addEventListener("contextmenu", prevent);

  let lastTs = -1;
  let rafId = 0;
  const tick = (ts) => {
    const dt = lastTs < 0 ? (1 / 60) : Math.min(0.05, Math.max(0.001, (ts - lastTs) / 1000));
    lastTs = ts;
    glue.orrery_web_step(dt);
    rafId = requestAnimationFrame(tick);
  };
  rafId = requestAnimationFrame(tick);

  return {
    exports: glue,
    verifyReplay() { return Boolean(glue.orrery_web_replay_ok()); },
    destroy() {
      cancelAnimationFrame(rafId);
      window.removeEventListener("resize", onResize);
      window.removeEventListener("keydown", onKeyDown);
      window.removeEventListener("keyup", onKeyUp);
      window.removeEventListener("pointermove", onMove);
      window.removeEventListener("pointerdown", onDown);
      window.removeEventListener("pointerup", onUp);
      viewportCanvas.removeEventListener("contextmenu", prevent);
      audio.onStopAll();
      threeHost.destroy();
    },
  };
}
