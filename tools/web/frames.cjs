const { serve, launch, silentAudio } = require('./browser.cjs');
const fs = require('node:fs');
const assert = require('node:assert/strict');

const [dir, output, resolution = '1280', seconds = '12'] = process.argv.slice(2);
if (!output) throw Error('Usage: node frames.cjs EXPORT_DIR OUTPUT.json [WIDTH] [SECONDS]');
const site = serve(dir);

function measure() {
    const proto = WebGL2RenderingContext.prototype;
    const frames = window.framesDrawn = [];
    const pending = [];
    let current, ext;
    for (const name of ['drawArrays', 'drawElements', 'drawArraysInstanced', 'drawElementsInstanced']) {
        const draw = proto[name];
        proto[name] = function (...args) {
            if (!current) {
                if (ext === undefined) ext = this.getExtension('EXT_disjoint_timer_query_webgl2');
                const frame = current = { at: performance.now(), draws: 0 };
                frames.push(frame);
                if (ext) {
                    const invalid = this.getParameter(ext.GPU_DISJOINT_EXT);
                    while (pending.length) {
                        const [query, old] = pending[0];
                        if (!invalid && !this.getQueryParameter(query, this.QUERY_RESULT_AVAILABLE)) break;
                        if (!invalid) old.gpu = this.getQueryParameter(query, this.QUERY_RESULT) / 1e6;
                        this.deleteQuery(query);
                        pending.shift();
                    }
                    const query = this.createQuery();
                    this.beginQuery(ext.TIME_ELAPSED_EXT, query);
                    pending.push([query, frame]);
                }
                queueMicrotask(() => {
                    if (ext) this.endQuery(ext.TIME_ELAPSED_EXT);
                    frame.submit = performance.now() - frame.at;
                    current = null;
                });
            }
            current.draws++;
            return draw.apply(this, args);
        };
    }
}

function stats(values) {
    const ordered = values.filter(Number.isFinite).sort((a, b) => a - b);
    return { n: ordered.length, p50: ordered[Math.floor(ordered.length / 2)], p95: ordered[Math.floor(ordered.length * 0.95)] };
}

async function run() {
    const browser = await launch();
    try {
        const width = Number(resolution);
        const viewport = {width, height: width * 9 / 16};
        const p = await browser.newPage({ viewport });
        const errors = [];
        p.on('pageerror', err => errors.push(String(err)));
        p.on('console', msg => {
            if (msg.type() === 'error' || /SCRIPT ERROR|SHADER ERROR/.test(msg.text())) errors.push(msg.text());
        });
        await p.addInitScript(silentAudio);
        await p.addInitScript(measure);
        const ready = p.waitForEvent('console', m => m.text().startsWith('Ready:'));
        await p.goto('http://127.0.0.1:' + site.address().port);
        await ready;
        await p.waitForFunction(() => window.framesDrawn.length >= 20);
        const menu = await p.evaluate(() => performance.now());
        await p.waitForTimeout(2500);
        const start = p.waitForEvent('console', m => m.text().startsWith('Race started: Dawnline, full.normal'));
        const endMenu = await p.evaluate(() => performance.now());
        await p.keyboard.press('Enter');
        await start;
        await p.waitForFunction(() => window.samples?.active >= 129);
        const flight = await p.evaluate(() => performance.now());
        await p.waitForTimeout(1000 * Number(seconds));
        const end = await p.evaluate(() => performance.now());
        await p.waitForTimeout(300);
        const raw = await p.evaluate(() => {
            const gl = document.getElementById('canvas').getContext('webgl2');
            const info = gl.getExtension('WEBGL_debug_renderer_info');
            return { device: info && gl.getParameter(info.UNMASKED_RENDERER_WEBGL),
                size: [gl.drawingBufferWidth, gl.drawingBufferHeight],
                frames: window.framesDrawn, audio: { ...window.samples, sink: audio.sinkId.type, state: audio.state } };
        });
        assert.deepEqual(errors, []);
        assert.equal(raw.audio.state, 'running');
        assert.equal(raw.audio.sink, 'none');
        assert(raw.audio.active > 200 * Number(seconds));
        const interval = (from, to) => {
            const rows = raw.frames.filter(r => r.at >= from && r.at < to);
            const dt = rows.slice(1).map((r, i) => r.at - rows[i].at);
            return { fps: rows.length * 1000 / (to - from), interval: stats(dt), gpu: stats(rows.map(r => r.gpu)),
                submit: stats(rows.map(r => r.submit)), draws: stats(rows.map(r => r.draws)), over25: dt.filter(ms => ms > 25).length };
        };
        const report = { browser: browser.version(), device: raw.device, size: raw.size, audio: raw.audio,
            menu: interval(menu, endMenu), race: interval(flight, end), times: [menu, endMenu, flight, end] };
        console.log(JSON.stringify(report));
        fs.writeFileSync(output, JSON.stringify({ ...report, frames: raw.frames }));
    } finally {
        await browser.close();
    }
}

site.listen(0, '127.0.0.1', () => run().finally(() => site.close()));
