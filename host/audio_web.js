// Minimal opt-in WebAudio host shim for Orrery (`orrery.view.audio`).
// Zero game logic, zero mixing policy — receives verified `AudioEvent` values from pure Sidra.

export function createWebAudioHost() {
  let ctx = null;
  let master = null;
  const ensure = () => {
    if (!ctx) {
      const AC = globalThis.AudioContext || globalThis.webkitAudioContext;
      if (!AC) return null;
      ctx = new AC();
      master = ctx.createGain();
      master.connect(ctx.destination);
    }
    if (ctx.state === "suspended") ctx.resume().catch(() => {});
    return ctx;
  };
  return {
    backendName: "webaudio",
    onPlay(ev) {
      const c = ensure();
      if (!c || ev.dropped || ev.effectiveGain <= 0) return;
      const osc = c.createOscillator();
      const gain = c.createGain();
      const panner = c.createStereoPanner ? c.createStereoPanner() : null;
      osc.frequency.value = 440 * Math.max(0.25, Math.min(4.0, ev.pitch || 1.0));
      gain.gain.value = Math.max(0, Math.min(1, ev.effectiveGain));
      if (panner) {
        panner.pan.value = Math.max(-1, Math.min(1, ev.pan || 0));
        osc.connect(gain); gain.connect(panner); panner.connect(master);
      } else {
        osc.connect(gain); gain.connect(master);
      }
      const now = c.currentTime;
      osc.start(now);
      osc.stop(now + 0.08);
    },
    onStopAll() { if (ctx) { ctx.close().catch(() => {}); ctx = null; master = null; } },
    onSetMaster(v) { if (master) master.gain.value = Math.max(0, Math.min(2, v)); },
  };
}
