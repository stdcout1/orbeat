const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');
const { serve, launch, silentAudio } = require('./browser.cjs');

const [dir, zip, out] = process.argv.slice(2);
if (!out) throw Error('Usage: node tools/web/solo.cjs EXPORT_DIR Daybreak.zip OUTPUT_DIR');
fs.mkdirSync(out, { recursive: true });
const site = serve(dir);

function readScreen() {
    const canvas = document.querySelector('#canvas');
    const image = document.createElement('canvas');
    image.width = canvas.width;
    image.height = canvas.height;
    const ctx = image.getContext('2d', { willReadFrequently: true });
    ctx.drawImage(canvas, 0, 0);
    const { data } = ctx.getImageData(0, 0, image.width, image.height);
    function ink(x, y, width, height, matches) {
        let count = 0, sumX = 0, sumY = 0;
        for (let j = y; j < y + height; j++) {
            for (let i = x; i < x + width; i++) {
                const p = (j * image.width + i) * 4;
                if (!matches(data[p], data[p + 1], data[p + 2])) continue;
                count++;
                sumX += i;
                sumY += j;
            }
        }
        return count ? { count, x: Math.round(sumX / count), y: Math.round(sumY / count) } : { count };
    }
    const count = (...args) => ink(...args).count;
    const near = (r, g, b) => (red, green, blue) =>
        Math.abs(red - r) < 20 && Math.abs(green - g) < 20 && Math.abs(blue - b) < 20;
    const signal = near(156, 249, 231);
    const ice = near(255, 251, 244);
    const tiers = ['easy', 'normal', 'hard', 'expert'];
    const tier = tiers.filter((_, i) => count(192 + 101 * i, 344, 94, 5, signal) > 75).join();
    const rows = [310, 380].map(y => count(95, y, 110, 24, (r, g, b) =>
        ice(r, g, b) || signal(r, g, b)) > 150);
    const moon = near(184, 223, 229);
    const aqua = (r, g, b) => g > 221 && b > 226 && r > 125 && b > r + 28;
    const gold = (r, g, b) => r > 234 && g > 200 && b > 169 && r > b + 32 && g > b + 15;
    const earlyOrLate = count(360, 674, 90, 22, moon) > 40;
    const hit = earlyOrLate && count(339, 630, 106, 42, aqua) > 300;
    const perfect = [223, 330].every(x => count(x, 630, 107, 42, gold) > 150);
    const view = {
        home: count(106, 300, 421, 80, signal) > 16000,
        play: count(96, 526, 244, 54, signal) > 6800,
        consent: count(96, 370, 207, 39, signal) > 4000,
        tier, rows,
        daybreakDescender: count(118, 281, 45, 9, ice) > 10,
        zipAlert: count(80, 644, 522, 62, near(255, 139, 148)) > 150,
        exit: count(1130, 22, 122, 45, moon) > 50,
        lights: count(980, 646, 270, 74, (r, g, b) => r > 145 && g > 70 && r > b + 30 && r > 1.23 * g),
        kmh: ink(588, 93, 104, 22, (r, g, b) => ice(r, g, b) && r >= g && g >= b),
        hit, perfect,
        results: count(87, 532, 234, 58, signal) > 8000 && count(80, 412, 450, 65, ice) > 600,
    };
    return { image, view };
}

function cachedSongs() {
    return new Promise((resolve, reject) => {
        const db = indexedDB.open('/userfs');
        db.onerror = () => reject(db.error);
        db.onsuccess = () => {
            if (!db.result.objectStoreNames.contains('FILE_DATA')) {
                db.result.close();
                return reject(Error('Missing user file store'));
            }
            const keys = db.result.transaction('FILE_DATA').objectStore('FILE_DATA').getAllKeys();
            db.result.close();
            keys.onerror = () => reject(keys.error);
            keys.onsuccess = () => resolve(keys.result.filter(k => /\/songs\/[0-9a-f]{64}\/audio\.wav$/.test(k)));
        };
    });
}

async function play(page, origin) {
    const errors = [];
    const logs = [];
    let daybreakStart;
    page.on('pageerror', e => errors.push(e));
    page.on('crash', () => errors.push('Chromium page crashed'));
    page.on('requestfailed', req => errors.push(`${req.url()}: ${req.failure().errorText}`));
    page.on('console', msg => {
        const text = msg.text();
        if (text === 'Race started: Daybreak, full.hard') daybreakStart = performance.now() + 3000;
        console.log(msg.type(), text);
        if (msg.type() === 'error' || /\b(ERROR|FATAL)\b/i.test(text)) errors.push(text);
        logs.push(text);
    });
    async function wait(label, test, timeout = 20000) {
        const end = Date.now() + timeout;
        while (Date.now() < end) {
            assert.deepEqual(errors, []);
            const result = await test();
            if (result) return result;
            await delay(50);
        }
        throw Error(`Timed out waiting for ${label}`);
    }
    function see(label, matches, timeout) {
        return wait(label, async () => {
            const screen = await page.evaluateHandle(readScreen);
            try {
                const view = await screen.evaluate(s => s.view);
                if (!matches(view)) return false;
                const png = await screen.evaluate(s => s.image.toDataURL().split(',')[1]);
                fs.writeFileSync(path.join(out, `${label}.png`), png, 'base64');
                console.log(label, JSON.stringify(view));
                return true;
            } finally {
                await screen.dispose();
            }
        }, timeout);
    }
    async function click(x, y) {
        await page.mouse.click(x, y, { delay: 80 });
        await page.mouse.move(700, 680);
    }
    const press = key => page.keyboard.press(key, { delay: 60 });
    const menu = (label, tier, daybreak = false, alert = false) => see(label, v =>
        v.play && v.tier === tier && v.daybreakDescender === daybreak && v.zipAlert === alert);
    async function boot(navigate, label) {
        logs.length = 0;
        await navigate();
        await page.waitForSelector('#status', { state: 'detached', timeout: 60000 });
        await setup(label, 'normal');
        assert(logs.includes('Ready: Dawnline (full.normal)'));
        assert(await page.evaluate(() => crossOriginIsolated && audio.sinkId.type === 'none'));
    }
    async function setup(label, tier, daybreak = false) {
        await see(label + '-home', v => v.home);
        await press('Enter');
        await menu(label, tier, daybreak);
    }
    async function choose(file) {
        const [picker] = await Promise.all([page.waitForEvent('filechooser'), click(534, 203)]);
        assert.equal(await picker.element().getAttribute('accept'), '.zip');
        await picker.setFiles(file);
    }
    async function start(song, tier, restart = false) {
        const index = logs.length;
        if (restart) await press('Enter');
        else await click(221, 555);
        await see(`${song}-${restart ? 'restart' : 'start'}`, v => v.exit && !v.play);
        assert(logs.slice(index).includes(`Race started: ${song}, full.${tier}`));
    }
    async function steer(horizontal, vertical, direction) {
        await page.keyboard.down(horizontal);
        await page.keyboard.down(vertical);
        await see(`${horizontal}-${vertical}`, ({ exit, kmh }) => exit && kmh.count > 55 &&
            direction * (kmh.x - 638) >= 7 && direction * (103 - kmh.y) >= 2);
        await page.keyboard.up(vertical);
        await page.keyboard.up(horizontal);
    }
    async function toggleEffects() {
        console.log('Toggle banking (V), lens motion (X), light trails (G)');
        for (const key of ['v', 'x', 'g']) await press(key);
    }
    async function boost(key, label, noteMS) {
        const target = daybreakStart + noteMS;
        assert(performance.now() < target, `Missed test input at ${noteMS} ms`);
        await delay(target - performance.now());
        await press(key);
        await see(`${key}-${label}`, v => v.exit && (v.hit || v.perfect), 430);
    }
    async function audioSample(after = 0) {
        await page.waitForFunction(n => window.samples?.active > n + 375, after);
        const audio = await page.evaluate(() => ({ state: window.audio.state, ...window.samples }));
        console.log('audio', audio);
        assert.equal(audio.state, 'running');
    }

    await page.addInitScript(silentAudio);
    await boot(() => page.goto(origin), 'menu');
    await click(239, 325);
    await menu('easy', 'easy');
    await click(542, 325);
    await menu('expert', 'expert');
    await start('Dawnline', 'expert');
    await see('horizon', v => v.exit && v.lights > 8);
    await press('h');
    await see('lights-off', v => v.exit && v.lights < 2);
    await press('h');
    await see('lights-on', v => v.exit && v.lights > 8);
    await press('Escape');
    await setup('escape', 'expert');

    await choose({ name: 'broken.zip', mimeType: 'application/zip', buffer: Buffer.from('not a zip') });
    await menu('invalid-zip', 'expert', false, true);
    assert.deepEqual(await page.evaluate(cachedSongs), []);
    await choose(zip);
    await see('consent', v => v.consent && !v.play);
    await press('Enter');
    await menu('imported', 'expert', true);
    const saved = await wait('Daybreak in IndexedDB', async () => {
        const songs = await page.evaluate(cachedSongs);
        return songs.length && songs;
    });
    assert.equal(saved.length, 1);
    console.log('cached', saved);
    await boot(() => page.reload(), 'reload');
    assert.deepEqual(await page.evaluate(cachedSongs), saved);
    await click(535, 264);
    await see('library', v => !v.play && v.rows[0] && v.rows[1]);
    await page.keyboard.type('dayb', { delay: 80 });
    await see('search', v => !v.play && v.rows[0] && !v.rows[1]);
    await press('Enter');
    await menu('cached-daybreak', 'normal', true);
    await click(441, 325);
    await menu('hard', 'hard', true);

    await start('Daybreak', 'hard');
    await steer('d', 'w', 1);
    await steer('ArrowLeft', 'ArrowDown', -1);
    await toggleEffects();
    await audioSample();
    await steer('ArrowRight', 'ArrowUp', 1);
    await steer('a', 's', -1);
    await boost('k', 'alternate-effects', 6125);
    await toggleEffects();
    await boost('l', 'default-effects', 11125);
    const finish = await wait('solo finish', () => logs.find(line => line.startsWith('Finish:')), 35000);
    assert.match(finish, /^Finish: solo, [1-9]\d*\.\d{3} m$/);
    await see('finish', v => v.results && !v.exit);
    const active = await page.evaluate(() => samples.active);
    console.log('active audio blocks at finish', active);
    await click(202, 560);
    await setup('return', 'hard', true);
    await start('Daybreak', 'hard', true);
    await audioSample(active);
    await press('Escape');
    await setup('restart-escape', 'hard', true);
    assert.deepEqual(errors, []);
}

site.listen(0, '127.0.0.1', async () => {
    let browser, page;
    try {
        browser = await launch();
        const origin = `http://127.0.0.1:${site.address().port}/`;
        console.log('Chromium', browser.version(), origin);
        page = await browser.newPage({ viewport: { width: 1280, height: 720 } });
        await play(page, origin);
        console.log('PASS');
    } catch (error) {
        await page?.screenshot({ path: path.join(out, 'failure.png') }).catch(() => {});
        throw error;
    } finally {
        site.close();
        await browser?.close();
    }
});
