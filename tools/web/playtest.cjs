// Real, unmodified release clients. Observe wire traffic; only interact via the UI.
const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');
const fs = require('node:fs');
const net = require('node:net');
const path = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');
const { serve, launch, silentAudio } = require('./browser.cjs');

const [dir, executable, zip, out] = process.argv.slice(2);
if (!out) throw Error('Usage: node playtest.cjs EXPORT_DIR ORBEAT_SERVER Daybreak.zip OUTPUT_DIR');
fs.mkdirSync(out, { recursive: true });
const host = '127.0.0.1';
const port = Number(process.env.RACE_PORT || 8787);
const site = serve(dir);
const measure = process.env.SHARE_BENCH ? require('./sharing.cjs') : null;
// The web client uses same-origin /race. Forward the upgrade including Origin.
site.on('upgrade', (req, socket, head) => {
    if (!['/race', '/race/file'].includes(req.url)) return socket.destroy();
    const peer = net.connect(port, host);
    peer.on('error', () => socket.destroy());
    socket.on('error', () => peer.destroy());
    const headers = Object.entries(req.headers).map(([k, v]) => `${k}: ${v}`);
    peer.write(`GET ${req.url} HTTP/1.1\r\n${headers.join('\r\n')}\r\n\r\n`);
    peer.write(head);
    if (measure) measure.pipe(socket, peer);
    else socket.pipe(peer).pipe(socket);
});

const errors = [];
async function player(browser, origin, name) {
    const page = await browser.newPage({ viewport: { width: 1280, height: 720 } });
    const messages = [];
    const logs = [];
    page.on('pageerror', error => errors.push(error));
    page.on('console', msg => {
        console.log(name, msg.type(), msg.text());
        if (msg.type() === 'error' || /SCRIPT ERROR|SHADER ERROR/.test(msg.text())) errors.push(msg.text());
        logs.push(msg.text());
    });
    const bytes = { up: 0, down: 0, files: 0 };
    page.on('websocket', socket => {
        const file = socket.url().endsWith('/file');
        if (file) bytes.files++;
        for (const event of ['framesent', 'framereceived']) socket.on(event, ({ payload }) => {
            if (file) {
                if (Buffer.isBuffer(payload)) bytes[event === 'framesent' ? 'up' : 'down'] += payload.length;
                return;
            }
            const msg = JSON.parse(payload);
            assert.equal(msg.v, 2);
            if (!['ping', 'pong', 'progress', 'pack'].includes(msg.type))
                console.log(name, event, msg.type, msg.seats?.map(s => [s.name, s.loaded, s.asking]) ?? '');
            if (msg.type === 'error') errors.push(msg.reason);
            messages.push(msg);
        });
    });
    async function wait(label, test, timeout = 20000) {
        const end = Date.now() + timeout;
        while (Date.now() < end) {
            assert.deepEqual(errors, []);
            const result = await test();
            if (result) return result;
            await delay(100);
        }
        await shot('timeout');
        throw Error(`${name}: timed out waiting for ${label}`);
    }
    const frame = (type, pred = () => true, timeout) =>
        wait(type, () => messages.find(m => m.type === type && pred(m)), timeout);
    const click = async (x, y) => {
        await page.mouse.click(x, y, { delay: 90 });
        await delay(240);
    };
    const shot = label => page.screenshot({ path: path.join(out, `${label}-${name}.png`) });
    async function menu() {
        await wait('menu', () => logs.some(line => line.startsWith('Ready:')), 60000);
        await delay(600);
        assert(await page.evaluate(() => crossOriginIsolated && audio.sinkId.type === 'none'));
    }
    await page.addInitScript(silentAudio);
    if (measure) await page.addInitScript(measure.observe);
    await page.goto(origin);
    await menu();
    await click(1040, 580);
    await page.keyboard.press('Control+a');
    await page.keyboard.type(name, { delay: 65 });
    await shot('menu');
    async function stored() {
        await wait('stored song', () => page.evaluate(() => new Promise((resolve, reject) => {
            const db = indexedDB.open('/userfs');
            db.onerror = () => reject(db.error);
            db.onsuccess = () => {
                const keys = db.result.transaction('FILE_DATA').objectStore('FILE_DATA').getAllKeys();
                keys.onsuccess = () => resolve(keys.result.some(k => /\/songs\/[0-9a-f]{64}\/audio\.wav$/.test(k)));
                db.result.close();
            };
        })));
    }
    async function loadSong() {
        const [picker] = await Promise.all([page.waitForEvent('filechooser'), click(530, 336)]);
        assert.equal(await picker.element().getAttribute('accept'), '.zip');
        await picker.setFiles(zip);
        await stored();
        await shot('import');
    }
    async function reload() {
        await stored();
        logs.length = messages.length = 0;
        await page.reload();
        await menu();
        await click(415, 336);
        await page.keyboard.type('dayb', {delay: 100});
        await page.keyboard.press('Enter');
        await delay(550);
        await shot('reload');
    }
    async function playing() {
        await frame('pack', p => p.rows.length === 2 && p.rows.every(r => r.mm > 0));
        await page.waitForFunction(() => window.samples?.active > 375);
        const audio = await page.evaluate(() => ({ state: window.audio.state, ...window.samples }));
        console.log(name, 'audio', audio);
        assert.equal(audio.state, 'running');
    }
    async function result() {
        const r = await frame('result', undefined, 35000);
        await wait('game result', () => logs.some(line => line.startsWith(`Finish: ${r.outcome},`)));
        await delay(450);
        await shot(r.outcome);
        return r;
    }
    return { page, frame, click, shot, loadSong, playing, result, bytes, reload, messages, stored };
}

async function play(browser, origin) {
    const pilots = await Promise.all(['Sol', 'Luna'].map(name => player(browser, origin, name)));
    const [a, b] = pilots;
    const both = fn => Promise.all(pilots.map(fn));
    await a.loadSong();
    await both(p => p.click(505, 263));
    await a.click(97, 465);
    await a.shot('permission');
    await a.click(142, 265);
    const { code, offer } = await a.frame('room');
    assert.match(code, /^[A-HJ-NP-Z2-9]{6}$/);
    assert.equal(offer.title, 'Daybreak');
    assert(offer.size > 0);
    await b.page.keyboard.type(code.toLowerCase(), { delay: 75 });
    await b.page.keyboard.press('Enter');
    assert.equal((await b.frame('join')).code, code);
    await b.frame('room');
    await delay(550);
    await b.shot('invite');
    await b.click(200, 583);
    const asked = await a.frame('room', m => m.seats.some(s => s.asking));
    await delay(400);
    await a.shot('approval');
    assert.equal(a.bytes.files + b.bytes.files, 0);
    await a.click(142, 650);
    assert(!a.messages.some(m => m.type === 'lock'));
    await a.click(226, 582);
    assert.equal((await a.frame('approve')).request_id, asked.seats.find(s => s.asking).request_id);
    const ready = await a.frame('room', m => m.seats.length === 2 && m.seats.every(s => s.loaded), 180000);
    assert.notEqual(ready.seats[0].hue, ready.seats[1].hue);
    console.log('Private transfer', offer.size, a.bytes, b.bytes);
    assert.equal(a.bytes.up, offer.size);
    assert.equal(b.bytes.down, offer.size);
    await b.stored();
    await both(p => p.shot('loaded'));
    if (measure) {
        assert.deepEqual(errors, []);
        await measure.report(a.page, b.page, offer, out);
        return;
    }
    await a.click(142, 650);
    await both(p => p.playing());
    assert.equal((await a.frame('start')).start_ms, (await b.frame('start')).start_ms);
    await both(p => p.shot('launch'));
    await a.page.keyboard.down('d');
    for (let i = 0; i < 12; i++) {
        await a.page.keyboard.press('Space', { delay: 50 });
        await delay(197);
    }
    await a.page.keyboard.up('d');
    await both(p => p.shot('flight'));
    await delay(2700);
    await both(p => p.shot('pass'));
    await b.page.keyboard.down('ArrowLeft');
    await delay(700);
    await b.page.keyboard.up('ArrowLeft');
    const [mine, theirs] = await both(p => p.result());
    assert.deepEqual([mine.outcome, theirs.outcome].sort(), ['loss', 'win']);
    assert.deepEqual(mine.rows, theirs.rows);
    for (const p of pilots) {
        const id = (await p.frame('matched')).id;
        assert.equal(mine.rows.find(r => r.id === id).mm, (await p.frame('finish')).mm);
    }
    console.log('Finish', mine.rows);
    await both(p => p.reload());
    await a.click(505, 216);
    await a.frame('waiting');
    assert.equal((await a.frame('queue')).key, offer.key);
    await b.click(505, 216);
    assert.equal((await b.frame('queue')).key, offer.key);
    await both(p => p.playing());
    await b.page.keyboard.down('ArrowLeft');
    await delay(1200);
    await b.page.keyboard.up('ArrowLeft');
    await b.shot('public');
    await b.page.keyboard.press('Escape');
    assert.equal((await a.result()).outcome, 'forfeit_win');
    await b.shot('quit');
    assert.equal(a.bytes.files + b.bytes.files, 2);
    assert.deepEqual(errors, []);
    console.log('PASS');
}

site.listen(0, host, async () => {
    const origin = `http://${host}:${site.address().port}`;
    const race = spawn(executable, ['--host', host, '--port', port, '--origin', origin], { stdio: 'inherit' });
    race.on('exit', code => { if (code) errors.push(`Server exited ${code}`); });
    let browser;
    try {
        browser = await launch();
        console.log('Chromium', browser.version(), origin);
        const attempts = measure ? Number(process.env.SHARE_BENCH) : 1;
        assert(Number.isInteger(attempts) && attempts > 0);
        for (let i = 0; i < attempts; i++) {
            await play(browser, origin);
            for (const context of browser.contexts()) await context.close();
        }
    } finally {
        race.kill();
        site.close();
        await browser?.close();
    }
});
