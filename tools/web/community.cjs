const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');
const { serve, launch, silentAudio, proxyRaces } = require('./browser.cjs');

const [dir, executable, zip, out] = process.argv.slice(2);
if (!out) throw Error('Usage: node community.cjs EXPORT_DIR ORBEAT_SERVER Daybreak.zip NEW_DIR');
fs.mkdirSync(out, { recursive: true });
const store = fs.mkdtempSync(path.join(out, 'catalog-'));
const host = '127.0.0.1';
const port = Number(process.env.RACE_PORT || 8787);
const site = serve(dir);
const errors = [];
proxyRaces(site, host, port);

async function player(browser, origin, name) {
    const page = await browser.newPage({ viewport: {width: 1280, height: 720} });
    const transfers = [];
    page.on('pageerror', e => errors.push(e.message));
    page.on('console', m => {
        console.log(name, m.text());
        if (m.type() === 'error' || /SCRIPT ERROR|SHADER ERROR/.test(m.text())) errors.push(m.text());
    });
    page.on('websocket', socket => {
        assert.equal(new URL(socket.url()).pathname, '/race/library');
        const tx = { up: 0, down: 0, sent: [], received: [] };
        transfers.push(tx);
        for (const event of ['framesent', 'framereceived']) {
            socket.on(event, ({ payload }) => {
                const sending = event === 'framesent';
                if (Buffer.isBuffer(payload)) {
                    tx[sending ? 'up' : 'down'] += payload.length;
                } else if (payload !== 'ok') {
                    const data = JSON.parse(payload);
                    tx[sending ? 'sent' : 'received'].push(data);
                    if (data.type === 'error') errors.push(data.reason);
                    console.log(name, event, data.type, tx.up, tx.down);
                }
            });
        }
    });
    await page.addInitScript(silentAudio);
    const shot = label => page.screenshot({path: path.join(out, label + '.png')});
    const click = async (x, y) => {
        await page.mouse.click(x, y, {delay: 70});
        await page.mouse.move(700, 680);
        await delay(320);
    };
    async function waitFor(label, predicate) {
        const deadline = Date.now() + 30000;
        do {
            assert.deepEqual(errors, []);
            if (await predicate()) return;
            await delay(90);
        } while (Date.now() < deadline);
        await shot(name + '-failure');
        throw Error('Timed out waiting for ' + label);
    }
    async function response(index, type) {
        await waitFor(type, () => transfers[index]?.received.some(m => m.type === type));
        await delay(420);
        return transfers[index].received.find(m => m.type === type);
    }
    async function pick() {
        const [picker] = await Promise.all([page.waitForEvent('filechooser'), click(534, 203)]);
        await picker.setFiles(zip);
        await delay(1400);
    }
    const ready = page.waitForEvent('console', m => m.text().startsWith('Ready: Dawnline'));
    await page.goto(origin);
    await ready;
    await page.waitForSelector('#status', {state: 'detached'});
    await delay(700);
    assert(await page.evaluate(() => crossOriginIsolated && audio.sinkId.type === 'none'));
    return {page, transfers, shot, click, waitFor, response, pick};
}

async function exercise(browser, origin) {
    const host = await player(browser, origin, 'host');
    await host.shot('home');
    await host.click(323, 341);
    await host.shot('setup');
    await host.click(485, 555);
    await host.page.waitForFunction(() => window.samples?.active >= 375);
    await host.shot('preview');
    await host.click(441, 325);
    await host.page.waitForFunction(() => samples.silentAfterStart > 170);
    await host.shot('hard');
    await host.page.keyboard.press('Escape');
    await delay(300);
    await host.click(323, 553);
    assert.equal((await host.response(0, 'page')).total, 0);
    await host.shot('empty');
    await host.page.keyboard.press('Escape');
    await delay(300);
    await host.shot('library-return');
    await host.click(323, 341);
    await host.page.evaluate(() => {
        const read = File.prototype.arrayBuffer;
        File.prototype.arrayBuffer = async function () {
            File.prototype.arrayBuffer = read;
            await new Promise(resolve => { window.resumeRead = resolve; });
            return read.call(this);
        };
    });
    const picking = host.pick();
    await host.page.waitForFunction(() => !!window.resumeRead);
    await host.page.keyboard.press('Escape');
    await host.click(323, 553);
    await host.shot('reading');
    await host.page.evaluate(() => resumeRead());
    await picking;
    await delay(450);
    await host.shot('consent');
    await host.page.keyboard.press('Enter');
    await delay(300);
    await host.shot('private');
    assert.equal(host.transfers.length, 1);
    await host.pick();
    assert.equal(host.transfers.length, 1);
    await host.click(200, 613);
    const {offer} = await host.response(1, 'published');
    assert.equal(offer.title, 'Daybreak');
    assert.equal(offer.map_id, 'full.hard');
    assert.deepEqual(host.transfers[1].sent, [{type: 'put', permission: true, offer}]);
    assert.equal(host.transfers[1].up, offer.size);
    await host.shot('published');
    await host.click(192, 563);
    await host.pick();
    await host.click(200, 613);
    assert.deepEqual((await host.response(2, 'duplicate')).offer, offer);
    assert.equal(host.transfers[2].up, 0);
    await host.shot('duplicate');
    await host.page.close();

    const guest = await player(browser, origin, 'guest');
    await guest.click(323, 553);
    assert.deepEqual((await guest.response(0, 'page')).items, [offer]);
    await guest.shot('community');
    await guest.click(333, 323);
    assert.deepEqual((await guest.response(1, 'file')).offer, offer);
    await guest.waitFor('all bytes', () => guest.transfers[1].down === offer.size);
    await delay(1100);
    await guest.shot('installed');
    await guest.page.keyboard.press('Escape');
    await delay(300);
    await guest.click(323, 553);
    assert.equal((await guest.response(2, 'page')).total, 1);
    await guest.click(333, 323);
    const started = guest.page.waitForEvent('console', m => m.text() === 'Race started: Daybreak, full.hard');
    await guest.page.keyboard.press('Enter');
    await started;
    await guest.page.waitForFunction(() => window.samples?.active > 375);
    await guest.shot('play');
    assert.equal(guest.transfers.length, 3);
    assert(guest.transfers.every(tx => tx.up === 0));
    assert.deepEqual(errors, []);
    fs.writeFileSync(path.join(out, 'wire.json'), JSON.stringify([host.transfers, guest.transfers]));
    console.log('PASS', offer.size, 'bytes; private by default, one publish, no duplicate upload, one download, cache reuse.');
}

site.listen(0, host, async () => {
    const origin = 'http://' + host + ':' + site.address().port;
    const server = spawn(executable, ['--host', host, '--port', port, '--origin', origin, '--library', store], {stdio: 'inherit'});
    server.on('exit', code => { if (code) errors.push('Server exited ' + code); });
    let browser;
    try {
        browser = await launch();
        await exercise(browser, origin);
    } catch (e) {
        for (const context of browser?.contexts() || []) {
            for (const page of context.pages()) await page.screenshot({path: path.join(out, 'failure.png')}).catch(() => {});
        }
        throw e;
    } finally {
        server.kill();
        site.close();
        await browser?.close();
    }
});
