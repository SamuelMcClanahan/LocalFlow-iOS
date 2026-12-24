import Foundation

/// The page that records in the keyboard's hidden web view (`KeyboardWebCapture`), kept here so
/// the tests can run it.
nonisolated enum KeyboardCapturePage {
    static let html = """
    <!doctype html><meta charset="utf-8"><script>
    let ctx, stream, source, node, running = false, generation = 0, revive = null, hasPermissionLabels = false;
    // A stop waiting for the buffer the processor still holds (`hexStop`), and its end, which a
    // new start waits for.
    let flushed = null, stopping = null;
    // For opening the microphone again (`heal`): the capture's constraints, when its track went
    // muted, the next try and its back-off, and the state the keyboard last heard (`report`).
    let constraints = null, mutedAt = 0, reopening = false, nextReopen = 0, backoff = 1000, reported = "";
    const post = (m) => webkit.messageHandlers.hex.postMessage(m);
    // Lockdown Mode leaves WebKit without getUserMedia and the Web Audio API, which no keyboard
    // API reports: the keyboard asks here, once per page, and says why a dictation can't start.
    post({ type: "capability", mic: !!(navigator.mediaDevices && navigator.mediaDevices.getUserMedia), audio: typeof AudioContext !== "undefined" });
    const release = (s, c) => {
      if (s) s.getTracks().forEach((t) => t.stop());
      if (c) c.close().catch(() => {});
    };
    const base = { channelCount: 1, echoCancellation: false, noiseSuppression: false, autoGainControl: false };
    // Labs › Voice isolation: WebKit's own voice processing, like iOS's voice modes.
    const isolated = { channelCount: 1, echoCancellation: true, noiseSuppression: true, autoGainControl: false };
    // The input named `label`, else (with `builtIn`) the iPhone's own. Labels stay empty
    // until this page has had the microphone once.
    async function chosenMicrophone(label, builtIn) {
      const inputs = (await navigator.mediaDevices.enumerateDevices()).filter((d) => d.kind === "audioinput");
      const found = (label && inputs.find((d) => d.label === label))
        || (builtIn && inputs.find((d) => /iphone|ipad|built-in/i.test(d.label)));
      return found ? found.deviceId : null;
    }
    const track = () => stream && stream.getAudioTracks()[0];
    // Tells the keyboard the context's state and the track's whenever either changes, so it
    // doesn't take an interrupted capture's silence for the end of the dictation.
    function report(cause) {
      if (!running || !ctx) return;
      const t = track();
      const state = { context: ctx.state, muted: !!(t && t.muted), ended: !t || t.readyState === "ended" };
      const key = state.context + state.muted + state.ended;
      if (key === reported && cause === "check") return;
      reported = key;
      post({ type: "state", cause, ...state, at: Date.now() });
    }
    function listen(t) {
      t.onmute = () => { if (t === track()) mutedAt = Date.now(); report("mute"); };
      t.onunmute = () => report("unmute");
      t.onended = () => report("ended");
    }
    // iOS gives the audio session to other sounds (a notification, an alarm, a call): WebKit
    // interrupts or suspends the context and mutes the track, may end it, and may leave either
    // so once the sound is over; the page then sends nothing. Every 250 ms: resume a context
    // that isn't running, then open the microphone again for a track that ended or stayed muted
    // 3 s, trying again after 1, 2, 4, then every 8 s. The same dictation carries on.
    function heal() {
      if (!running || !ctx) return;
      report("check");
      if (ctx.state !== "running") {
        if (ctx.state !== "closed") ctx.resume().catch(() => {});
        return;
      }
      const t = track();
      const ended = !t || t.readyState === "ended";
      if (!ended && !(t.muted && Date.now() - mutedAt >= 3000)) return;
      if (reopening || Date.now() < nextReopen) return;
      reopen(ended ? "ended" : "muted");
    }
    async function reopen(why) {
      reopening = true;
      const start = generation;
      report("opening the microphone again, track " + why);
      try {
        const s = await navigator.mediaDevices.getUserMedia(constraints);
        if (start !== generation || !running) return release(s);
        const old = stream;
        try { source.disconnect(); } catch (e) {}
        stream = s;
        source = ctx.createMediaStreamSource(s);
        source.connect(node);
        listen(track());
        mutedAt = Date.now();
        if (!track().muted) backoff = 1000;
        release(old);
        report("microphone opened again");
      } catch (error) {
        report("opening the microphone again failed: " + ((error && error.name) || String(error)));
      } finally {
        reopening = false;
        nextReopen = Date.now() + backoff;
        backoff = Math.min(8000, backoff * 2);
      }
    }
    const openMicrophone = (audio, id) =>
      navigator.mediaDevices.getUserMedia({ audio: id ? { ...audio, deviceId: { exact: id } } : audio });
    // `known` is the ID the chosen input had on an earlier page: this one can't look it up until
    // it has had the microphone, but WebKit opens it by ID already.
    async function hexStart(label, builtIn, voiceIsolation, known) {
      while (stopping) await stopping;
      if (running) return;
      running = true;
      // A hexStop while this start waits (a slide off the LocalFlow key right after touch-down)
      // makes it stale: it releases what it opened instead of going on.
      const start = ++generation;
      const stale = () => start !== generation;
      const audio = voiceIsolation ? isolated : base;
      let s = null, c = null;
      try {
        const choosing = !!label || builtIn;
        let id = !choosing ? null : hasPermissionLabels ? await chosenMicrophone(label, builtIn) : known;
        if (stale()) return;
        const listed = Date.now();
        try {
          s = await openMicrophone(audio, id);
        } catch (error) {
          if (!id || !error || error.name !== "OverconstrainedError") throw error;
          if (stale()) return;
          id = null;
          s = await openMicrophone(audio, id);
        }
        if (stale()) return release(s);
        hasPermissionLabels = true;
        const opened = Date.now();
        // Opened without an ID, iOS may record from connected AirPods or another headset while
        // WebKit labels the track as the iPhone's microphone, so only opening by ID is sure.
        if (choosing && !id) {
          id = await chosenMicrophone(label, builtIn);
          if (stale()) return release(s);
          if (id) {
            s.getTracks().forEach((t) => t.stop());
            s = await openMicrophone(audio, id);
            if (stale()) return release(s);
          }
        }
        const finalDeviceId = id || (s.getAudioTracks()[0] && s.getAudioTracks()[0].getSettings().deviceId) || null;
        const mic = Date.now();
        try { c = new AudioContext({ sampleRate: 16000 }); } catch (e) { c = new AudioContext(); }
        await c.resume();
        if (stale()) return release(s, c);
        stream = s;
        ctx = c;
        constraints = { audio: finalDeviceId ? { ...audio, deviceId: { ideal: finalDeviceId } } : audio };
        mutedAt = Date.now();
        listen(track());
        c.onstatechange = () => report("statechange");
        source = ctx.createMediaStreamSource(stream);
        const bufferFrames = ctx.sampleRate <= 24000 ? 1024 : 4096;
        node = ctx.createScriptProcessor(bufferFrames, 1, 1);
        node.onaudioprocess = (event) => {
          if (!running && !flushed) return;
          const input = event.inputBuffer.getChannelData(0);
          const pcm = new Int16Array(input.length);
          let peak = 0;
          for (let i = 0; i < input.length; i++) {
            const s = Math.max(-1, Math.min(1, input[i]));
            peak = Math.max(peak, Math.abs(s));
            pcm[i] = s < 0 ? s * 0x8000 : s * 0x7fff;
          }
          const bytes = new Uint8Array(pcm.buffer);
          let binary = "";
          for (let i = 0; i < bytes.length; i += 0x8000) binary += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
          post({ type: "pcm", data: btoa(binary), peak });
          if (flushed) flushed();
        };
        source.connect(node);
        node.connect(ctx.destination);
        revive = setInterval(heal, 250);
        post({ type: "started", rate: ctx.sampleRate, frames: bufferFrames, device: stream.getAudioTracks()[0].label, chosen: id, listed, opened, mic, audio: Date.now() });
      } catch (error) {
        if (stale()) return release(s, c);
        running = false;
        // What it opened before taking it on; hexStop releases what it took.
        if (s !== stream) release(s, c);
        post({ type: "error", message: (error && (error.name + ": " + error.message)) || String(error) });
      }
    }
    // The processor hands audio over 4,096 samples at a time (85 ms at 48 kHz), so at a stop it
    // still holds the end of what was said before the tap: the stop waits for that buffer (at
    // most 250 ms, for a context that went quiet) before it lets the microphone go. A second
    // stop meanwhile (the keyboard hiding) stops at once.
    async function hexStop(discardBuffer = false) {
      generation++;
      const wasRunning = running;
      running = false;
      if (revive) { clearInterval(revive); revive = null; }
      if (flushed) flushed();
      let done = () => {};
      if (wasRunning) stopping = new Promise((resolve) => (done = resolve));
      if (!discardBuffer && wasRunning && node && ctx && ctx.state === "running") {
        await new Promise((resolve) => {
          const timer = setTimeout(() => flushed && flushed(), 250);
          flushed = () => { clearTimeout(timer); flushed = null; resolve(); };
        });
      }
      try { node && node.disconnect(); source && source.disconnect(); } catch (e) {}
      if (stream) stream.getTracks().forEach((t) => t.stop());
      if (ctx) { try { await ctx.close(); } catch (e) {} }
      ctx = stream = source = node = constraints = null;
      reopening = false;
      nextReopen = 0;
      backoff = 1000;
      reported = "";
      post({ type: "stopped" });
      if (wasRunning) stopping = null;
      done();
    }
    </script>
    """
}

/// The capture page's IDs for the microphones it recorded from, by the name asked for (none for
/// the iPhone's own). A page sees no IDs until it has had a microphone once, and opening "any"
/// for that takes the one iOS prefers: with AirPods connected, theirs, which moves them to call
/// audio. So only the first dictation after an install does it, and later pages open by ID.
/// WebKit keeps an ID as long as the keyboard's website data; the page replaces one that no
/// longer opens.
nonisolated struct KeyboardMicrophoneIDs {
    static let key = "capture.microphoneIDs"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    subscript(microphone: String?) -> String? {
        get { defaults.dictionary(forKey: Self.key)?[microphone ?? ""] as? String }
        nonmutating set {
            guard self[microphone] != newValue else { return }
            var ids = defaults.dictionary(forKey: Self.key) ?? [:]
            ids[microphone ?? ""] = newValue
            defaults.set(ids, forKey: Self.key)
        }
    }
}
