const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const rtt = Number(process.env.SHARE_RTT_MS || 0);
const mbps = Number(process.env.SHARE_MBPS || 0);
assert(Number.isFinite(rtt) && rtt >= 0 && Number.isFinite(mbps) && mbps >= 0);

function route(from, to) {
    if (!rtt && !mbps) return from.pipe(to);
    from.setNoDelay(true);
    let freeAt = 0;
    const pending = [];
    function drain() {
        while (pending.length && !to.destroyed) {
            const delay = pending[0].at - performance.now();
            if (delay > 0) return setTimeout(drain, Math.ceil(delay));
            pending.shift().send();
        }
    }
    const enqueue = (chunk, send) => {
        freeAt = Math.max(freeAt, performance.now()) + (mbps ? chunk.length * 0.008 / mbps : 0);
        pending.push({at: freeAt + rtt / 2, send});
        if (pending.length === 1) drain();
    };
    from.on('data', chunk => enqueue(chunk, () => to.write(chunk)));
    from.on('end', () => enqueue([], () => to.end()));
}

function pipe(socket, peer) {
    route(socket, peer);
    route(peer, socket);
}

function observe() {
    const t = window.timings = { acks: [], sent: 0, received: 0 };
    const now = () => performance.now();
    const read = File.prototype.arrayBuffer;
    File.prototype.arrayBuffer = function () {
        t.pick = now();
        const promise = read.call(this);
        const then = promise.then.bind(promise);
        promise.then = (done, fail) => then(bytes => {
            t.buffer = now();
            const result = done(bytes);
            t.imported = now();
            return result;
        }, fail);
        return promise;
    };
    addEventListener('mousedown', () => { t.click = now(); }, true);
    window.WebSocket = class extends WebSocket {
        constructor(...args) {
            super(...args);
            this.file = this.url.endsWith('/file');
            this.addEventListener('message', event => {
                if (this.file) {
                    if (event.data === 'ok') t.acks.push(now());
                    else {
                        t.downStart ??= now();
                        t.received += event.data.byteLength;
                        t.downEnd = now();
                    }
                } else {
                    const m = JSON.parse(event.data);
                    if (m.type === 'ticket') t.ticket = now();
                    if (m.type === 'room' && m.seats.length === 2 && m.seats.every(s => s.loaded))
                        t.ready ??= now();
                }
            });
        }
        send(bytes) {
            if (this.file && typeof bytes !== 'string') {
                t.upStart ??= now();
                t.sent += bytes.byteLength;
            }
            if (!this.file) {
                const m = JSON.parse(bytes);
                if (m.type === 'approve') t.approve = t.click;
                if (m.type === 'create') {
                    t.host = t.click;
                    t.created = now();
                }
                if (m.type === 'loaded') t.loaded = now();
            }
            return super.send(bytes);
        }
    };
}

async function report(host, guest, offer, out) {
    const [a, b] = await Promise.all([host, guest].map(p => p.evaluate(() => window.timings)));
    assert.equal(a.sent, offer.size);
    assert.equal(b.received, offer.size);
    assert.equal(a.acks.length, Math.ceil(offer.size / 262144));
    const times = {
        import: a.imported - a.pick,
        packAndConnect: a.created - a.host,
        upload: a.acks.at(-1) - a.upStart,
        approvalToAck: a.acks.at(-1) - a.approve,
        download: b.downEnd - b.downStart,
        install: b.loaded - b.downEnd,
        ready: a.ready - a.approve,
    };
    for (const [name, ms] of Object.entries(times)) assert(ms >= 0 && Number.isFinite(ms), name);
    const row = { rtt, mbps, bytes: offer.size, key: offer.key, times, host: a, guest: b };
    fs.writeFileSync(path.join(out, 'sharing.jsonl'), JSON.stringify(row) + '\n', { flag: 'wx' });
    console.log('SHARING ms', JSON.stringify(times));
}

module.exports = { pipe, observe, report };
