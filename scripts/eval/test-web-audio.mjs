#!/usr/bin/env node
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const swiftPath = path.join(repo, 'Keyboard/WebAudioSource.swift');
const swiftSource = fs.readFileSync(swiftPath, 'utf8');

const pageMatch = swiftSource.match(/private static let page = """\n([\s\S]*?)\n\s*"""/);
assert.ok(pageMatch, 'Could not extract embedded HTML page from Keyboard/WebAudioSource.swift');
const scriptMatch = pageMatch[1].match(/<script>([\s\S]*?)<\/script>/);
assert.ok(scriptMatch, 'Could not extract <script> from WebAudioSource.swift page');
const pageScript = scriptMatch[1];

function createHarness(options = {}) {
  let nowMs = 1000;
  let nextTimerId = 1;
  const timers = new Map();
  const messages = [];
  const events = [];
  const streams = [];
  const contexts = [];
  let gumBehavior = options.getUserMedia ?? (() => Promise.resolve(makeStream()));

  function makeStream() {
    const track = {
      readyState: 'live',
      stopped: false,
      onended: null,
      stop() {
        this.stopped = true;
        this.readyState = 'ended';
      },
      triggerEnded() {
        this.readyState = 'ended';
        this.onended?.();
      },
    };
    const stream = {
      id: streams.length + 1,
      track,
      getTracks: () => [track],
      getAudioTracks: () => [track],
    };
    streams.push(stream);
    return stream;
  }

  class FakeAudioContext {
    constructor(opts) {
      events.push('new AudioContext');
      this.opts = opts;
      this.sampleRate = 48000;
      this.state = 'suspended';
      this.closed = false;
      this.onstatechange = null;
      this.destination = { kind: 'destination' };
      this.processor = null;
      contexts.push(this);
    }
    async resume() {
      events.push('context.resume');
      this.state = 'running';
    }
    async close() {
      events.push('context.close');
      this.closed = true;
      this.state = 'closed';
    }
    createScriptProcessor(size, inputs, outputs) {
      this.processor = {
        size, inputs, outputs,
        onaudioprocess: null,
        disconnected: false,
        connect() {},
        disconnect() { this.disconnected = true; },
      };
      return this.processor;
    }
    createGain() {
      return {
        gain: { value: 1 },
        connect() {},
        disconnect() {},
      };
    }
    createMediaStreamSource(stream) {
      return {
        stream,
        connect() {},
        disconnect() {},
      };
    }
    emitAudio(amplitude = 0.05, frames = 1024) {
      if (!this.processor?.onaudioprocess) return false;
      const data = new Float32Array(frames);
      for (let i = 0; i < frames; i++) data[i] = Math.sin(i * 0.2) * amplitude;
      this.processor.onaudioprocess({
        inputBuffer: { getChannelData: () => data },
      });
      return true;
    }
    triggerStateChange(newState) {
      this.state = newState;
      this.onstatechange?.();
    }
  }

  const audioSession = {
    type: 'auto',
    state: 'active',
    onstatechange: null,
  };

  const sandbox = {
    Int16Array,
    Uint8Array,
    Float32Array,
    Math,
    btoa: (str) => Buffer.from(str, 'binary').toString('base64'),
    performance: { now: () => nowMs },
    setTimeout(fn, delay = 0) {
      const id = nextTimerId++;
      timers.set(id, { fn, due: nowMs + delay, interval: null });
      return id;
    },
    clearTimeout(id) { timers.delete(id); },
    setInterval(fn, delay) {
      const id = nextTimerId++;
      timers.set(id, { fn, due: nowMs + delay, interval: delay });
      return id;
    },
    clearInterval(id) { timers.delete(id); },
    AudioContext: FakeAudioContext,
    navigator: {
      audioSession,
      mediaDevices: {
        getUserMedia(constraints) {
          events.push('getUserMedia');
          return gumBehavior(constraints, makeStream);
        },
      },
    },
    webkit: {
      messageHandlers: {
        capture: {
          postMessage(msg) {
            messages.push(JSON.parse(JSON.stringify(msg)));
          },
        },
      },
    },
  };
  sandbox.window = sandbox;

  const ctx = vm.createContext(sandbox);
  vm.runInContext(pageScript, ctx);

  async function flushMicrotasks() {
    for (let i = 0; i < 12; i++) await Promise.resolve();
  }

  async function advanceTime(ms) {
    const target = nowMs + ms;
    while (true) {
      let next = null;
      for (const [id, t] of timers.entries()) {
        if (t.due <= target && (!next || t.due < next.t.due)) next = { id, t };
      }
      if (!next) break;
      nowMs = next.t.due;
      if (next.t.interval != null) {
        next.t.due = nowMs + next.t.interval;
      } else {
        timers.delete(next.id);
      }
      next.t.fn();
      await flushMicrotasks();
    }
    nowMs = target;
  }

  return {
    sandbox,
    messages,
    events,
    streams,
    contexts,
    audioSession,
    timers,
    makeStream,
    setGetUserMedia(fn) { gumBehavior = fn; },
    flushMicrotasks,
    advanceTime,
    evalJS(code) { return vm.runInContext(code, ctx); },
  };
}

const tests = [];
function test(name, fn) { tests.push({ name, fn }); }

test('cold start creates AudioContext AFTER getUserMedia and streams 16 kHz audio', async () => {
  const h = createHarness();
  assert.deepEqual(h.messages, [{ type: 'ready' }]);
  h.sandbox.startCapture();
  await h.flushMicrotasks();
  const gumIdx = h.events.indexOf('getUserMedia');
  const ctxIdx = h.events.indexOf('new AudioContext');
  assert.ok(gumIdx >= 0 && ctxIdx > gumIdx, `Expected AudioContext after getUserMedia, got: ${h.events}`);
  assert.equal(h.messages.at(-1).type, 'started');
  assert.equal(h.messages.at(-1).sampleRate, 48000);
  assert.equal(h.contexts.length, 1);
  assert.ok(h.contexts[0].emitAudio(0.1, 1024));
  const audioMsg = h.messages.find((m) => m.type === 'audio');
  assert.ok(audioMsg, 'Expected audio chunk message');
  const pcmBytes = Buffer.from(audioMsg.data, 'base64');
  assert.ok(pcmBytes.length >= 600 && pcmBytes.length <= 720, `Unexpected downsampled PCM bytes: ${pcmBytes.length}`);
});

test('warm reuse flushes preroll and streams live audio', async () => {
  const h = createHarness();
  h.sandbox.startCapture();
  await h.flushMicrotasks();
  h.sandbox.stopCapture();
  h.contexts[0].emitAudio(0.05, 1024);
  h.contexts[0].emitAudio(0.05, 1024);
  const countBefore = h.messages.length;
  h.sandbox.startCapture();
  await h.flushMicrotasks();
  const fresh = h.messages.slice(countBefore);
  assert.equal(fresh.filter((m) => m.type === 'audio').length, 2, 'Expected 2 preroll chunks flushed');
  assert.equal(fresh.at(-1).type, 'started');
  assert.equal(fresh.at(-1).warm, true);
  assert.equal(h.contexts.length, 1, 'Expected existing warm AudioContext reused');
});

test('dead track or suspended context on warm reuse tears down and reopens cleanly', async () => {
  const h = createHarness();
  h.sandbox.startCapture();
  await h.flushMicrotasks();
  h.sandbox.stopCapture();
  // Simulate iOS suspending AudioContext / ending track across app switch
  h.contexts[0].state = 'suspended';
  h.streams[0].track.readyState = 'ended';
  h.sandbox.startCapture();
  await h.flushMicrotasks();
  assert.equal(h.contexts.length, 2, 'Must recreate AudioContext when warm session is dead');
  assert.equal(h.contexts[0].closed, true, 'Old dead context must be closed');
  assert.equal(h.messages.at(-1).type, 'started');
  assert.equal(h.messages.at(-1).warm, undefined, 'Reopened session must not report warm');
  assert.ok(h.contexts[1].emitAudio(0.1, 1024));
  assert.equal(h.messages.at(-1).type, 'audio');
});

test('rapid app-switch cycles with coolDown never leak tracks or wedge', async () => {
  const h = createHarness();
  for (let i = 0; i < 5; i++) {
    h.sandbox.startCapture();
    await h.flushMicrotasks();
    assert.ok(h.contexts.at(-1).emitAudio(0.08, 1024));
    h.sandbox.stopCapture();
    h.evalJS('warm?.cleanup(); 0');
    await h.flushMicrotasks();
  }
  assert.equal(h.streams.length, 5);
  assert.ok(h.streams.every((s) => s.track.stopped), 'All previous mic tracks must be stopped');
  assert.ok(h.contexts.every((c) => c.closed), 'All previous AudioContexts must be closed');
  assert.equal(h.timers.size, 0, 'No leaked timers after cleanup');
});

test('no-audio watchdog interrupts stuck silent stream after 2 s', async () => {
  const h = createHarness();
  h.sandbox.startCapture();
  await h.flushMicrotasks();
  for (let i = 0; i < 5; i++) {
    h.sandbox.captureHeartbeat();
    await h.advanceTime(500);
  }
  const interrupted = h.messages.find((m) => m.type === 'interrupted');
  assert.ok(interrupted, 'Expected no-audio watchdog interruption');
  assert.equal(interrupted.reason, 'no-audio');
  assert.equal(h.streams[0].track.stopped, true);
  assert.equal(h.contexts[0].closed, true);
});

test('heartbeat watchdog interrupts orphaned recording after 3 s', async () => {
  const h = createHarness();
  h.sandbox.startCapture();
  await h.flushMicrotasks();
  h.contexts[0].emitAudio(0.1, 1024);
  await h.advanceTime(3600);
  const interrupted = h.messages.find((m) => m.type === 'interrupted');
  assert.ok(interrupted, 'Expected heartbeat-expired interruption');
  assert.equal(interrupted.reason, 'heartbeat-expired');
  assert.equal(h.streams[0].track.stopped, true);
});

test('NotAllowedError reports failure cleanly and recovers on next attempt', async () => {
  const h = createHarness({
    getUserMedia: () => Promise.reject(Object.assign(new Error('Permission denied'), { name: 'NotAllowedError' })),
  });
  h.sandbox.startCapture();
  await h.flushMicrotasks();
  const failed = h.messages.find((m) => m.type === 'failed');
  assert.ok(failed && failed.reason.includes('NotAllowedError'));
  h.setGetUserMedia((_, makeStream) => Promise.resolve(makeStream()));
  h.sandbox.startCapture();
  await h.flushMicrotasks();
  assert.equal(h.messages.at(-1).type, 'started');
});

test('coolDown while getUserMedia is pending stops late-arriving track immediately', async () => {
  let resolveGum;
  const h = createHarness({
    getUserMedia: (_, makeStream) => new Promise((resolve) => { resolveGum = () => resolve(makeStream()); }),
  });
  h.sandbox.startCapture();
  await h.flushMicrotasks();
  h.evalJS('warm?.cleanup(); 0');
  resolveGum();
  await h.flushMicrotasks();
  assert.equal(h.streams.length, 1);
  assert.equal(h.streams[0].track.stopped, true, 'Late-arriving track must be stopped immediately');
  assert.equal(h.contexts.length, 0, 'Must not construct AudioContext after cleanup');
});

let passed = 0;
for (const t of tests) {
  try {
    await t.fn();
    passed++;
  } catch (err) {
    console.error(`FAIL: ${t.name}`);
    console.error(err);
    process.exit(1);
  }
}
console.log(`WebAudioSource JS tests passed: ${passed}/${tests.length}`);
