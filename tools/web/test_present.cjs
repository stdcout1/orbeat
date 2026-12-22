const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const present = require('./present.cjs');

if (!process.argv[2]) throw Error('Usage: node test_present.cjs UNMODIFIED_INDEX.js');
const original = fs.readFileSync(process.argv[2], 'utf8');
const patched = present(original);
assert.throws(() => present(original + ' '), /Unsupported/);
assert.throws(() => present(patched), /Unsupported/);
new vm.Script(patched);

function runtime(source) {
    const section = (start, end) => source.slice(source.indexOf(start), source.indexOf(end));
    const env = { Module: {}, HEAP32: new Int32Array(4), growMemViews() {} };
    vm.runInNewContext(section('var GodotEventListeners=', 'var GodotInputGamepads=') +
        section('var GodotInput=', 'var GodotDisplayVK=') +
        section('function _godot_js_display_setup_canvas', 'function _godot_js_display_size_update') +
        section('var GL={', 'var __emscripten_proxied_gl_context_activated') +
        section('var _emscripten_glBindBuffer=', 'var _emscripten_glGenerateMipmap=') +
        section('var _emscripten_webgl_do_commit_frame=', 'function _emscripten_webgl_create_context_proxied'), env);
    return env;
}

function open({ GL }, handle, scissor, antialias = false) {
    const gl = new Proxy({
        FRAMEBUFFER: 36160, READ_FRAMEBUFFER: 36008, DRAW_FRAMEBUFFER: 36009, SCISSOR_TEST: 3089,
        canvas: { width: 3840, height: 2160 }, scissor, queries: [], blits: 0, draws: 0,
        getContextAttributes() { return { antialias }; },
        createBuffer() { return { owner: this }; },
        createVertexArray() { return { owner: this }; },
        fenceSync() { return { owner: this }; },
        createFramebuffer() { return { owner: this }; },
        bindFramebuffer(target, fbo) {
            if (fbo && fbo.owner !== this) return;
            if (target === 36160 || target === 36008) this.read = fbo;
            if (target === 36160 || target === 36009) this.draw = fbo;
        },
        deleteFramebuffer(fbo) {
            if (this.read === fbo) this.read = null;
            if (this.draw === fbo) this.draw = null;
        },
        isEnabled(cap) { this.queries.push(cap); return this.scissor; },
        enable(cap) { if (cap === 3089) this.scissor = true; },
        disable(cap) { if (cap === 3089) this.scissor = false; },
        getParameter(key) {
            this.queries.push(key);
            if (key === 3089) return this.scissor;
            if (key === 36006) return this.draw;
            return null;
        },
        blitFramebuffer(...args) {
            assert.equal(this.read, context.defaultFbo);
            assert.equal(this.draw, null);
            assert.equal(this.scissor, false);
            const { width, height } = this.canvas;
            assert.deepEqual(args, [0, 0, width, height, 0, 0, width, height, 16384, 9728]);
            this.blits++;
        },
        drawArrays() { this.draws++; },
    }, { get: (obj, key) => key in obj ? obj[key] : () => {} });
    const context = GL.contexts[handle] = { GLctx: gl };
    GL.createOffscreenFramebuffer(context);
    GL.makeContextCurrent(handle);
    gl.queries.length = 0;
    return gl;
}

function commit(env, queries = []) {
    const { GLctx: gl } = env;
    const { read, draw, scissor, blits } = gl;
    assert.equal(env._emscripten_webgl_do_commit_frame(), 0);
    assert.equal(gl.blits, blits + 1);
    assert.deepEqual(gl.queries, queries);
    assert.equal(gl.read, read);
    assert.equal(gl.draw, draw);
    assert.equal(gl.scissor, scissor);
}

function checkReleasedNames(app) {
    const { GL, HEAP32 } = app;
    const ctx = open(app, 1, true);
    for (const [kind, table] of [['Buffers', GL.buffers], ['VertexArrays', GL.vaos]]) {
        const make = app['_emscripten_glGen' + kind];
        const drop = app['_emscripten_glDelete' + kind];
        make(2, 0);
        const [kept, released] = HEAP32;
        const first = table[kept], old = table[released];
        drop(1, 4);
        drop(1, 4);
        HEAP32[1] = 0;
        drop(1, 4);
        make(2, 4);
        assert(HEAP32[2] > 0);
        assert.equal(new Set(HEAP32.subarray(0, 3)).size, 3);
        assert.equal(HEAP32[1], released);
        assert.notEqual(table[released], old);
        assert.equal(table[released].owner, ctx);
        const start = GL.counter;
        for (let i = 0; i < 10000; i++) {
            drop(2, 4);
            make(2, 4);
        }
        assert.equal(GL.counter, start);
        assert.equal(table[kept], first);
    }
    const sync = app._emscripten_glFenceSync(37143, 0);
    const fence = GL.syncs[sync];
    app._emscripten_glDeleteSync(sync);
    app._emscripten_glDeleteSync(sync);
    assert.equal(GL.lastError, 1281);
    const other = open(app, 2, false);
    assert.equal(app._emscripten_glFenceSync(37143, 0), sync);
    assert.notEqual(GL.syncs[sync], fence);
    assert.equal(GL.syncs[sync].owner, other);
    assert.notEqual(app._emscripten_glFenceSync(37143, 0), sync);
}

function display(search = '', innerWidth = 1920, innerHeight = 1080, devicePixelRatio = 1) {
    const env = runtime(patched);
    const { canvas } = open(env, 1, true);
    Object.assign(canvas, { style: {}, addEventListener() {} });
    const window = Object.assign(new EventTarget(), { location: { search }, innerWidth, innerHeight, devicePixelRatio });
    const document = new EventTarget();
    let now = 0;
    Object.assign(env, {
        window, document, URLSearchParams, ENVIRONMENT_IS_PTHREAD: false,
        GodotConfig: { canvas, canvas_resize_policy: 2 }, performance: { now: () => now },
        _emscripten_webgl_get_current_context: () => 1,
    });
    env._godot_js_display_setup_canvas(1280, 720, false, true);
    function frames(count, gap) {
        for (let i = 0; i < count; i++) {
            now += gap;
            assert.equal(env._emscripten_webgl_do_commit_frame(), 0);
            env.GodotDisplayScreen.updateSize();
        }
        return [canvas.width, canvas.height];
    }
    frames(1, 0);
    return { canvas, window, document, frames, input: env.GodotInput };
}

function checkBacking() {
    const gpu = display('', 1920, 1080, 2);
    gpu.frames(1, 5000);
    assert.deepEqual(gpu.frames(600, 17), [3840, 2160]);
    assert.deepEqual(gpu.frames(40, 33), [3840, 2160]);
    for (const hidden of [true, false]) {
        gpu.document.hidden = hidden;
        gpu.document.dispatchEvent(new Event('visibilitychange'));
        if (hidden) gpu.frames(30, 1000);
    }
    gpu.frames(1, 60000);
    assert.deepEqual(gpu.frames(20, 33), [3840, 2160]);
    assert.deepEqual(gpu.frames(30, 33), [1920, 1080]);
    assert.deepEqual(gpu.frames(60, 33), [1280, 720]);
    assert.deepEqual(gpu.frames(120, 33), [1280, 720]);
    assert.deepEqual(gpu.frames(40, 60), [800, 450]);
    assert.deepEqual(gpu.frames(300, 16), [800, 450]);
    assert.equal(gpu.canvas.style.width, '1920px');
    assert.equal(gpu.canvas.style.height, '1080px');
    const point = gpu.input.computePosition({ clientX: 490, clientY: 560 }, { x: 10, y: 20, width: 1920, height: 1080 });
    assert.deepEqual([...point], [200, 225]);
    assert.deepEqual(gpu.frames(60, 55), [640, 360]);
    assert.deepEqual(gpu.frames(100, 100), [640, 360]);

    const resized = display();
    assert.deepEqual(resized.frames(5, 500), [1920, 1080]);
    Object.assign(resized.window, { innerWidth: 1600, innerHeight: 900 });
    resized.window.dispatchEvent(new Event('resize'));
    assert.deepEqual(resized.frames(1, 500), [1600, 900]);
    assert.deepEqual(resized.frames(100, 24), [1600, 900]);
    assert.deepEqual(resized.frames(150, 25), [1280, 720]);

    for (const quality of ['full', 'native'])
        assert.deepEqual(display('?quality=' + quality).frames(100, 500), [1920, 1080]);
    const capped = display('?quality=fast');
    assert.deepEqual(capped.frames(1, 16), [640, 360]);
    assert.deepEqual(capped.frames(100, 500), [640, 360]);
    capped.window.innerWidth = 900;
    capped.window.innerHeight = 1600;
    assert.deepEqual(capped.frames(1, 16), [360, 640]);
    assert.equal(capped.canvas.style.width, '900px');
    assert.equal(capped.canvas.style.height, '1600px');
    const tiny = display('?quality=180p');
    assert.deepEqual(tiny.frames(30, 16), [320, 180]);
    assert.equal(tiny.canvas.style.width, '1920px');
    for (const query of ['', '?quality=fast', '?quality=180p'])
        assert.deepEqual(display(query, 320, 180).frames(100, 500), [320, 180]);
}

checkBacking();
console.log('PASS: visible commit pressure, quality overrides, CSS bounds and pointer mapping');
checkReleasedNames(runtime(patched));
const base = runtime(original);
open(base, 1, true);
commit(base, [3089, 36006]);
const app = runtime(patched);
const first = open(app, 1, true);
commit(app);
app._emscripten_glGenFramebuffers(2, 0);
app._emscripten_glBindFramebuffer(36160, app.HEAP32[0]);
app._emscripten_glBindFramebuffer(36008, app.HEAP32[1]);
const { read, draw, blitFramebuffer } = first;
assert.notEqual(read, draw);
first.blitFramebuffer = () => { throw Error('failed blit'); };
assert.throws(app._emscripten_webgl_do_commit_frame, /failed blit/);
assert.equal(first.read, read);
assert.equal(first.draw, draw);
assert.equal(first.scissor, true);
first.blitFramebuffer = blitFramebuffer;
app._emscripten_glDisable(3089);
commit(app);
open(app, 2, false);
app._emscripten_glBindFramebuffer(36009, app.HEAP32[0]);
app._emscripten_glEnable(3089);
app._emscripten_glDisable(3042);
commit(app);
app.GL.makeContextCurrent(1);
first.canvas.width = 1920;
commit(app);
app._emscripten_glDeleteFramebuffers(1, 0);
commit(app);
app._emscripten_glBindFramebuffer(36009, 0);
app._emscripten_glDeleteFramebuffers(1, 4);
commit(app);
const fallback = open(app, 3, true, true);
assert.equal(app._emscripten_webgl_do_commit_frame(), 0);
assert.equal(fallback.draws, 1);
assert.equal(fallback.blits, 0);
assert.equal(fallback.scissor, true);
assert.equal(fallback.draw, app.GL.currentContext.defaultFbo);
assert.deepEqual(fallback.queries.slice(0, 2), [3089, 36006]);
console.log('PASS: two stock present queries, zero with native blit; GL state, context switches and shader fallback');
