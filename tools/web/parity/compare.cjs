const assert = require('node:assert/strict');
const { once } = require('node:events');
const fs = require('node:fs');
const path = require('node:path');
const { serve, launch, silentAudio } = require('../browser.cjs');
const { notes } = require('../../../songs/dawnline/package/maps/full.expert.json');
const { song } = require('../../../songs/dawnline/package/manifest.json');

const [site, out] = process.argv.slice(2);
const prefix = 'ORBEAT_PARITY ';
const tolerance = { path: 1e-5, score: 1e-6 };

async function capture() {
    const server = serve(site);
    const browser = await launch();
    try {
        server.listen(0, '127.0.0.1');
        await once(server, 'listening');
        const page = await browser.newPage();
        const errors = [];
        page.on('pageerror', e => errors.push(e.message));
        page.on('console', msg => {
            if (msg.type() === 'error' || /ERROR:|SCRIPT ERROR|SHADER ERROR/.test(msg.text())) {
                errors.push(msg.text());
            }
        });
        await page.addInitScript(silentAudio);
        const [message] = await Promise.all([
            page.waitForEvent('console', {
                predicate: msg => msg.text().startsWith(prefix), timeout: 60000,
            }),
            page.goto(`http://127.0.0.1:${server.address().port}/`),
        ]);
        assert(await page.evaluate(() => crossOriginIsolated && window.audio?.sinkId.type === 'none'));
        assert.deepEqual(errors, []);
        return { line: message.text(), chromium: browser.version() };
    } finally {
        server.close();
        await browser.close();
    }
}

function save(name, line) {
    assert(line?.startsWith(prefix), `Missing ${name} trace`);
    const trace = JSON.parse(line.slice(prefix.length));
    fs.writeFileSync(path.join(out, `${name}.json`), JSON.stringify(trace, null, 2) + '\n');
    return trace;
}

function expectedTargets() {
    const chords = new Map();
    for (const { time_ms } of notes) chords.set(time_ms, (chords.get(time_ms) || 0) + 1);
    const targets = new Map();
    let start = -Infinity;
    for (const [ms, mass] of chords) {
        if (ms - start >= 91) start = ms;
        targets.set(start, Math.max(targets.get(start) || 0, mass));
    }
    return targets;
}

function check({ chart, crossings, events, frames, finish, normal }) {
    const { flow, practice } = normal;
    assert.equal(flow.targets.length, 384);
    assert.equal(practice.targets.length, 255);
    assert.deepEqual(flow.main, practice.targets);
    assert.deepEqual(practice.main, practice.targets);
    assert.deepEqual(flow.targets.filter(t => t >= 2475 && t <= 4375), [2625, 3125, 3625, 4125]);
    for (const run of [flow, practice]) {
        assert.equal(run.hits, run.targets.length);
        assert.equal(run.first_pace, 32.5);
    }
    const targets = expectedTargets();
    assert.deepEqual(chart, { title: 'Dawnline', map: 'full.expert', duration_ms: song.duration_ms,
        rows: notes.length, targets: targets.size });
    assert.deepEqual(events.slice(0, 14).map(e => [e.kind, e.time_ms, e.at_ms]), [
        ['stray', -1, 14.75], ['hit', 125, 15], ['hit', 625, 579.75],
        ['perfect', 875, 830], ['perfect', 1125, 1170], ['hit', 1375, 1420.25],
        ['hit', 1512, 1568.5], ['hit', 1625, 1735], ['miss', 1875, 1985],
        ['stray', -1, 1985.25], ['perfect', 2125, 2125], ['perfect', 2375, 2375],
        ['hit', 2625, 2569], ['hit', 2512, 2575],
    ]);
    for (const e of events) {
        if (e.time_ms < 0) continue;
        assert(targets.has(e.time_ms), `Unknown or repeated target: ${e.time_ms}`);
        assert.equal(e.mass, targets.get(e.time_ms), `Chord mass at ${e.time_ms}`);
        targets.delete(e.time_ms);
    }
    assert.equal(targets.size, 0, 'Unjudged targets');
    const count = kind => events.filter(e => e.kind === kind).length;
    assert.equal(finish.finished, true);
    assert.equal(finish.hits, count('perfect') + count('hit'));
    assert.equal(finish.misses, count('miss'));
    assert.equal(finish.errors, count('stray'));
    assert.equal(finish.collisions, count('crash'));
    assert.equal(finish.skims, count('skim'));
    assert(finish.hits > 400 && finish.misses > 100 && finish.best_streak > 3);
    assert(crossings.length > 10 && finish.skims > 0 && finish.collisions > 0);
    assert(events.filter(e => e.mass >= 3 && e.kind === 'perfect').length > 100);
    assert(frames.length > 1100 && frames[0].ms === -3000);
    assert(frames.every((f, i) => !i ||
        (f.ms > frames[i - 1].ms && f.distance_m >= frames[i - 1].distance_m)));
    assert.equal(frames.find(f => f.ms === 0).distance_m, 0);
    assert.equal(frames.find(f => f.ms === 830).surge, 15);
    assert.equal(frames.find(f => f.ms === 1985.25).surge, 0);
    assert(frames.some(f => Math.hypot(...f.pull) > 0.5));
    assert(frames.some(f => Math.abs(f.xy[0]) > 3 && Math.abs(f.xy[1]) > 1));
    const last = frames.at(-1);
    assert.equal(last.ms, song.duration_ms);
    assert(last.distance_m > 4000 && last.origin[2] < -3000);
}

function compare(desktop, wasm) {
    assert.deepEqual(desktop.chart, wasm.chart);
    assert.deepEqual(desktop.events, wasm.events);
    assert.deepEqual(desktop.finish, wasm.finish);
    const maxDelta = { path: 0, score: 0 };
    function near(group, a, b, where) {
        const delta = Math.abs(a - b);
        assert(Number.isFinite(a) && Number.isFinite(b) && delta <= tolerance[group],
            `${where}: desktop ${a}, WASM ${b} (limit ${tolerance[group]})`);
        maxDelta[group] = Math.max(maxDelta[group], delta);
    }
    for (const mode of ['flow', 'practice']) {
        const { meters: native, ...a } = desktop.normal[mode];
        const { meters: web, ...b } = wasm.normal[mode];
        assert.deepEqual(a, b);
        near('score', native, web, mode);
    }
    assert.equal(desktop.crossings.length, wasm.crossings.length);
    for (const [i, a] of desktop.crossings.entries()) {
        const b = wasm.crossings[i];
        assert.equal(a.kind, b.kind);
        assert.equal(a.time_ms, b.time_ms);
        assert.equal(a.release_ms, b.release_ms);
        near('path', a.radius, b.radius, `radius at ${a.time_ms}`);
        for (const j of [0, 1]) near('path', a.center[j], b.center[j], `center at ${a.time_ms}`);
    }
    assert.equal(desktop.frames.length, wasm.frames.length);
    for (const [i, a] of desktop.frames.entries()) {
        const b = wasm.frames[i];
        assert.equal(a.ms, b.ms);
        for (const key of ['xy', 'pull', 'origin', 'forward']) {
            const size = key === 'xy' || key === 'pull' ? 2 : 3;
            for (let j = 0; j < size; j++) {
                near('path', a[key][j], b[key][j], `${key}[${j}] at ${a.ms}`);
            }
        }
        for (const key of ['distance_m', 'speed_mps', 'surge']) {
            near('score', a[key], b[key], `${key} at ${a.ms}`);
        }
    }
    return maxDelta;
}

async function run() {
    const log = fs.readFileSync(path.join(out, 'desktop.log'), 'utf8');
    const desktop = save('desktop', log.split('\n').find(s => s.startsWith(prefix)));
    const { line, chromium } = await capture();
    const wasm = save('wasm', line);
    assert.equal(desktop.web, false);
    assert.equal(wasm.web, true);
    assert.equal(desktop.stream, 'AudioStreamWAV');
    assert.equal(wasm.stream, 'AudioStreamOggVorbis');
    check(desktop);
    check(wasm);
    const maxDelta = compare(desktop, wasm);
    const { chart, crossings, events, frames, finish } = desktop;
    const normal = Object.fromEntries(Object.entries(desktop.normal).map(
        ([mode, {hits, first_pace, meters}]) => [mode, {hits, first_pace, meters}]));
    console.log(JSON.stringify({ chromium, chart, normal, crossings: crossings.length, events: events.length,
        frames: frames.length, finish, distance_m: frames.at(-1).distance_m, tolerance, maxDelta }, null, 2));
}

run();
