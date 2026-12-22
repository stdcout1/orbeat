// Run a real release with Chromium's silent Web Audio sink, never host output.
const { serve, launch, silentAudio } = require('./browser.cjs');
const [dir, screenshot] = process.argv.slice(2);
if (!dir || !screenshot) throw Error('Usage: node smoke.cjs EXPORT_DIR SCREENSHOT.png');
const server = serve(dir);

async function smoke() {
    const browser = await launch();
    try {
        console.log('Chromium', browser.version());
        const page = await browser.newPage({ viewport: { width: 640, height: 360 } });
        let errors = 0;
        page.on('pageerror', e => { console.error(e); errors++; });
        page.on('console', msg => {
            console.log(msg.type(), msg.text());
            if (msg.type() === 'error' || /SCRIPT ERROR|SHADER ERROR/.test(msg.text())) errors++;
        });
        await page.addInitScript(silentAudio);
        await page.goto(`http://127.0.0.1:${server.address().port}/`);
        await page.waitForSelector('#status', { state: 'detached', timeout: 60000 });
        await page.mouse.click(320, 180);
        for (const key of (process.env.WEB_KEYS || 'Enter,Enter').split(',')) {
            await page.keyboard.press(key);
            await page.waitForTimeout(180);
        }
        await page.waitForTimeout(10000);
        await page.screenshot({ path: screenshot });
        const result = await page.evaluate(() => {
            const gl = document.getElementById('canvas').getContext('webgl2');
            const ext = gl.getExtension('WEBGL_debug_renderer_info');
            return {
                renderer: ext && gl.getParameter(ext.UNMASKED_RENDERER_WEBGL),
                isolated: crossOriginIsolated, state: audio.state, rate: audio.sampleRate,
                elapsed: audio.currentTime, sink: audio.sinkId.type, ...window.samples,
                transfers: performance.getEntriesByType('resource').filter(e => /\.(wasm|pck)$/.test(e.name))
                    .map(e => [e.name, e.encodedBodySize, e.decodedBodySize]),
            };
        });
        console.log(result);
        if (errors || !result.isolated || result.state !== 'running' || !(result.active > 375)) {
            throw Error(`Release smoke failed; ${errors} browser errors`);
        }
    } finally {
        await browser.close();
    }
}
server.listen(0, '127.0.0.1', () => smoke().finally(() => server.close()));
