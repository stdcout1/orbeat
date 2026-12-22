const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const [dir, ...profiles] = process.argv.slice(2);
if (!profiles.length) throw Error('Usage: node compare-sharing.cjs DIR PROFILE [...]');

function summary(rows, field) {
    const sorted = rows.map(row => row.times[field]).sort((a, b) => a - b);
    assert(sorted.every(ms => Number.isFinite(ms) && ms > 0));
    return [sorted[0], sorted[2], sorted[4]];
}

for (const profile of profiles) {
    function group(name) {
        return [1, 2, 3, 4, 5].map(i => {
            const file = path.join(dir, `${profile}-${name}-${i}`, 'sharing.jsonl');
            return JSON.parse(fs.readFileSync(file, 'utf8'));
        });
    }
    const base = group('base');
    const windowed = group('window');
    const { bytes, key, rtt, mbps } = base[0];
    const groups = Math.ceil(bytes / 262144);
    for (const row of [...base, ...windowed]) {
        assert.deepEqual([row.bytes, row.key, row.rtt, row.mbps], [bytes, key, rtt, mbps]);
        assert.equal(row.host.sent, bytes);
        assert.equal(row.host.acks.length, groups);
        assert.equal(row.guest.received, bytes);
        assert(row.host.ready && row.guest.ready);
        assert.equal(row.times.upload, row.host.acks.at(-1) - row.host.upStart);
    }
    const floor = mbps > 0 ? bytes * 0.008 / mbps : null;
    const times = {};
    for (const field of Object.keys(base[0].times)) {
        const old = summary(base, field);
        const current = summary(windowed, field);
        times[field] = { old, current, medianSpeedup: old[1] / current[1],
            observedMinimumSpeedup: old[0] / current[2], observedMinimumSaving: 1 - current[2] / old[0] };
    }
    console.log(JSON.stringify({ profile, bytes, groups, rtt, mbps, payloadFloorMs: floor, times }));
}
