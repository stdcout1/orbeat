const fs = require('node:fs');
const assert = require('node:assert/strict');
const { setTimeout: pause } = require('node:timers/promises');
const { serve, launch, silentAudio } = require('./browser.cjs');
const chart = require('../../songs/dawnline/package/maps/full.normal.json');

const [dir, file, widthText = '1920', secondsText = '18'] = process.argv.slice(2);
const width = Number(widthText);
const duration = Number(secondsText) * 1000;
if (!file || !Number.isInteger(width / 16) || width < 320 || !(duration >= 6e3 && duration <= 144e3))
    throw Error('Usage: node pacing.cjs EXPORT_DIR NEW.json [WIDTH] [SECONDS]');
const site = serve(dir);

function watch() {
    const frames = [], keys = [], ticks = [];
    const trial = window.trial = { frames, keys, ticks };
    const log = console.log;
    console.log = function (...args) {
        if (String(args[0]).startsWith('Web detail:')) trial.detail = args[0].split(': ')[1];
        if (String(args[0]).startsWith('Race started:')) trial.start = performance.now();
        return log.apply(this, args);
    };
    window.addEventListener('keydown', event => keys.push([event.code, performance.now()]), true);
    window.addEventListener('webglcontextlost', () => { trial.lost = true; }, true);
    function pulse(stamp) {
        ticks.push([stamp, performance.now()]);
        requestAnimationFrame(pulse);
    }
    requestAnimationFrame(pulse);
    const gl = WebGL2RenderingContext.prototype;
    let batch;
    for (const name of ['drawArrays', 'drawElements', 'drawArraysInstanced', 'drawElementsInstanced']) {
        const draw = gl[name];
        gl[name] = function (...a) {
            if (!batch) {
                batch = { at: performance.now(), tick: ticks.length, draws: 0 };
                frames.push(batch);
                queueMicrotask(() => {
                    batch.end = performance.now();
                    batch = null;
                });
            }
            batch.draws++;
            return draw.apply(this, a);
        };
    }
}

function workload() {
    const events = [];
    let last = -Infinity;
    for (const { time_ms: at } of chart.notes) {
        if (at >= duration - 80) break;
        if (at - last <= 90) continue;
        last = at;
        if (at % 12000 < 6400 || at % 12000 > 7100)
            events.push([at, 'press', events.length % 2 ? 'KeyL' : 'KeyK']);
    }
    const moves = ['ArrowRight', 'ArrowLeft', 'ArrowUp', 'ArrowLeft', 'ArrowDown', 'ArrowRight'];
    for (let i = 0, at = 340; at + 560 < duration; ++i, at += 1350) {
        const key = moves[i % moves.length];
        events.push([at, 'down', key], [at + 520, 'up', key]);
    }
    return events.sort((a, b) => a[0] - b[0]);
}

function quantiles(rows) {
    rows.sort((a, b) => a - b);
    const value = q => rows[Math.ceil(q * rows.length) - 1];
    return { p50: value(.5), p95: value(.95), p99: value(.99), max: value(1) };
}

function pacing(times, start, end) {
    const gaps = [];
    for (let i = 1; i < times.length; ++i) {
        if (times[i] >= start && times[i - 1] < end) gaps.push(times[i] - times[i - 1]);
    }
    assert(gaps.length > 0 && times[0] < start && times.at(-1) >= end);
    const count = times.filter(t => t >= start && t < end).length;
    return { count, fps: count * 1000 / (end - start), over25: gaps.filter(n => n > 25).length,
        over50: gaps.filter(n => n > 50).length, ...quantiles(gaps) };
}

async function play(browser) {
    const page = await browser.newPage({ viewport: { width, height: width * 9 / 16 } });
    const errors = [];
    page.on('pageerror', e => errors.push(e.message));
    page.on('console', m => {
        if (m.type() === 'error' || /SCRIPT ERROR|SHADER ERROR/.test(m.text())) errors.push(m.text());
    });
    page.on('response', r => { if (r.status() >= 400) errors.push([r.status(), r.url()]); });
    await page.addInitScript(silentAudio);
    await page.addInitScript(watch);
    const ready = page.waitForEvent('console', m => m.text().startsWith('Ready: Dawnline'));
    const quality = process.env.WEB_QUALITY;
    const url = new URL('http://127.0.0.1:' + site.address().port);
    if (quality) url.searchParams.set('quality', quality);
    await page.goto(url.href);
    await ready;
    await page.waitForFunction(() => trial.frames.length >= 20);
    const menuStart = await page.evaluate(() => performance.now());
    await pause(2100);
    const race = page.waitForEvent('console', m => m.text().startsWith('Race started: Dawnline, full.normal'));
    if (!process.env.OLD_MENU) {
        await page.keyboard.press('Enter');
        await pause(600);
    }
    await page.keyboard.press('Enter');
    await race;
    const zero = performance.now() + 3000;
    const events = workload();
    for (const [ms, method, key] of events) {
        await pause(Math.max(0, zero + ms - performance.now()));
        await page.keyboard[method](key);
    }
    await pause(Math.max(0, zero + duration + 450 - performance.now()));
    const raw = await page.evaluate(() => {
        const gl = document.querySelector('canvas').getContext('webgl2');
        const info = gl.getExtension('WEBGL_debug_renderer_info');
        return { ...trial, device: info && gl.getParameter(info.UNMASKED_RENDERER_WEBGL),
            size: [gl.drawingBufferWidth, gl.drawingBufferHeight], css: [innerWidth, innerHeight],
            audio: { ...window.samples, state: audio.state, sink: audio.sinkId.type, rate: audio.sampleRate } };
    });
    const start = raw.start + 3000, end = start + duration;
    const frames = raw.frames.filter(r => r.at >= start && r.at < end);
    const ending = raw.frames.map(r => r.end);
    const pressed = events.filter(e => e[1] !== 'up');
    const keys = raw.keys.filter(k => k[0] !== 'Enter');
    assert.deepEqual(errors, []);
    assert(!raw.lost && Number.isFinite(start) && raw.audio.active > duration * 0.25);
    assert.equal(raw.audio.state, 'running');
    assert.equal(raw.audio.sink, 'none');
    assert.deepEqual(keys.map(k => k[0]), pressed.map(k => k[2]));
    assert.equal(raw.css[0], width);
    assert(frames.length > duration * .005 && frames.every(f => f.draws > 10));
    const report = { browser: browser.version(), detail: raw.detail, device: raw.device, css: raw.css, size: raw.size, duration,
        errors: errors.length, keys: keys.length, audio: raw.audio, draws: quantiles(frames.map(f => f.draws)),
        inputDelay: quantiles(keys.map((k, i) => k[1] - start - pressed[i][0])),
        menu: pacing(ending, menuStart, menuStart + 2000), race: pacing(ending, start, end),
        submit: quantiles(frames.map(r => r.end - r.at)),
        callbacks: pacing(raw.ticks.map(t => t[1]), start, end) };
    fs.writeFileSync(file, JSON.stringify({ report, menuStart, start, events, raw }), { flag: 'wx' });
    console.log(JSON.stringify(report));
}

site.listen(0, '127.0.0.1', async () => {
    let browser;
    try {
        browser = await launch();
        await play(browser);
    } finally {
        await browser?.close();
        site.close();
    }
});
