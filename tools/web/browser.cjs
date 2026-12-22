// Run a real release with Chromium's silent Web Audio sink, never host output.
const fs = require('node:fs');
const path = require('node:path');
const http = require('node:http');
const { chromium } = require(process.env.PLAYWRIGHT_CORE || 'playwright-core');
const types = { html: 'text/html', js: 'text/javascript', wasm: 'application/wasm',
    pck: 'application/octet-stream', png: 'image/png' };

function serve(dir) {
    return http.createServer((req, res) => {
        const url = req.url.split('?', 1)[0];
        const name = url === '/' ? 'index.html' : url.slice(1);
        const file = path.join(dir, name);
        if (!/^index\.[a-z.-]+$/.test(name) || !fs.existsSync(file)) {
            res.writeHead(404).end();
            return;
        }
        const br = req.headers['accept-encoding']?.includes('br') && fs.existsSync(file + '.br');
        const source = br ? file + '.br' : file;
        res.writeHead(200, {
            'Cross-Origin-Opener-Policy': 'same-origin',
            'Cross-Origin-Embedder-Policy': 'require-corp',
            'Content-Type': types[name.split('.').pop()],
            'Content-Length': fs.statSync(source).size,
            'Vary': 'Accept-Encoding',
            ...(br ? { 'Content-Encoding': 'br' } : {}),
        });
        fs.createReadStream(source).pipe(res);
    });
}

function launch() {
    return chromium.launch({
        executablePath: process.env.CHROMIUM || 'chromium',
        args: ['--disable-audio-output', '--mute-audio', '--alsa-output-device=null',
            ...(process.env.WEB_GPU === '1' ? ['--enable-gpu', '--use-angle=gl'] :
                ['--use-angle=swiftshader', '--enable-unsafe-swiftshader'])],
        env: { ...process.env, PULSE_SERVER: 'unix:/dev/null', PIPEWIRE_REMOTE: '/dev/null' },
    });
}

function silentAudio() {
    window.AudioContext = class extends AudioContext {
        constructor(opts) {
            super({ ...opts, sinkId: { type: 'none' } });
            if (this.sinkId?.type !== 'none') throw Error('Need silent AudioContext');
            window.audio = this;
        }
    };
    window.AudioWorkletNode = class extends AudioWorkletNode {
        constructor(ctx, name, opts) {
            super(ctx, name, opts);
            if (name !== 'godot-processor') return;
            // Count whole output blocks on the audio thread, even during a slow frame.
            const source = `registerProcessor('probe', class extends AudioWorkletProcessor {
                active = 0; silent = 0;
                process([channels]) {
                    if (channels.some(c => c.some(v => v !== 0))) this.active++;
                    else if (this.active) this.silent++;
                    if ((this.active + this.silent) % 128 === 1)
                        this.port.postMessage({active: this.active, silentAfterStart: this.silent});
                    return true;
                }
            });`;
            const url = URL.createObjectURL(new Blob([source], {type: 'text/javascript'}));
            ctx.audioWorklet.addModule(url).then(() => {
                const probe = new AudioWorkletNode(ctx, 'probe');
                probe.port.onmessage = e => { window.samples = e.data; };
                this.connect(probe).connect(ctx.destination);
                URL.revokeObjectURL(url);
            });
        }
    };
}

function proxyRaces(site, host, port, measurement) {
    const net = require('node:net');
    site.on('upgrade', (req, socket, head) => {
        if (!['/race', '/race/file', '/race/library'].includes(req.url)) return socket.destroy();
        const peer = net.connect(port, host);
        peer.on('error', () => socket.destroy());
        socket.on('error', () => peer.destroy());
        const headers = Object.entries(req.headers).map(([k, v]) => `${k}: ${v}`);
        peer.write(`GET ${req.url} HTTP/1.1\r\n${headers.join('\r\n')}\r\n\r\n`);
        peer.write(head);
        if (measurement) measurement.pipe(socket, peer);
        else socket.pipe(peer).pipe(socket);
    });
}

module.exports = { serve, launch, silentAudio, proxyRaces };
