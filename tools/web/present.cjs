const { createHash } = require('node:crypto');
const fs = require('node:fs');

const threadedGodot472 = 'b36e196b5133162768cab98ce74095feae597acee650162589ad50a764050c64';

function present(source) {
    const hash = createHash('sha256').update(source).digest('hex');
    if (hash !== threadedGodot472) throw Error(`Unsupported Godot Web template: SHA-256 ${hash}`);
    function replace(marker, code) {
        if (!source.includes(marker) || source.indexOf(marker) !== source.lastIndexOf(marker))
            throw Error(`Expected one Emscripten match: ${marker}`);
        source = source.replace(marker, code);
    }

    const setup = 'GodotDisplayScreen.hidpi=!!p_hidpi;';
    replace(setup, `${setup}
        const screen = GodotDisplayScreen;
        const quality = new URLSearchParams(window.location.search).get('quality');
        const floor = 640 * 360;
        screen.pixelLimit = quality === 'fast' ? floor : quality === '180p' ? 320 * 180 : Infinity;
        if (!['fast', '180p', 'full', 'native'].includes(quality)) {
            const fullHD = 1920 * 1080, hd = 1280 * 720, sd = 800 * 450;
            let previous, elapsed = 0, frames = 0, slow = 0;
            function reset() {
                previous = undefined;
                elapsed = frames = slow = 0;
            }
            GodotEventListeners.add(document, 'visibilitychange', reset, false);
            GodotEventListeners.add(window, 'resize', reset, false);
            screen.presented = target => {
                const pixels = canvas.width * canvas.height;
                if (target !== canvas || document.hidden || pixels <= floor) return;
                const now = performance.now();
                if (previous !== undefined) {
                    const gap = now - previous;
                    elapsed += Math.min(250, gap);
                    if (gap >= (pixels > hd ? 25 : 40)) slow++;
                    frames++;
                }
                previous = now;
                if (elapsed < 1500) return;
                if (slow > frames / 2)
                    screen.pixelLimit = pixels > fullHD ? fullHD : pixels > hd ? hd : pixels > sd ? sd : floor;
                reset();
            };
        }
    `);
    const commit = 'GL.blitOffscreenFramebuffer(GL.currentContext);';
    replace(commit, `${commit}GodotDisplayScreen.presented?.(GL.currentContext.GLctx.canvas);`);
    const sized = 'if(canvas.style.width!==csw';
    replace(sized, `
        if (wantsFullWindow && width * height > GodotDisplayScreen.pixelLimit) {
            const ratio = Math.sqrt(GodotDisplayScreen.pixelLimit / (width * height));
            width = Math.max(1, Math.floor(width * ratio));
            height = Math.max(1, Math.floor(height * ratio));
        }
        ${sized}`);

    const allocate = 'getNewId:table=>{';
    replace(allocate, allocate + 'if(table.released?.length)return table.released.pop();');
    for (const table of ['GL.buffers', 'GL.vaos', 'GL.syncs']) {
        const slot = table + '[id]';
        replace(slot + '=null', `if(${slot}){${slot}=null;(${table}.released??=[]).push(id)}`);
    }

    const nativeBlit = 'if(gl.blitFramebuffer&&!context.defaultFboForbidBlitFramebuffer){';
    const colorTarget = 'context.defaultColorTarget=gl.createTexture();';
    replace(colorTarget, `${nativeBlit}
        context.presentState = {
            scissor: gl.isEnabled(gl.SCISSOR_TEST), read: fbo, draw: fbo, owned: new WeakSet()
        };
    }${colorTarget}`);
    for (const method of ['enable', 'disable']) {
        const call = `GLctx.${method}(x0)`;
        replace(`x0=>${call};`, `x0=>{
            ${call};
            if (x0 === GLctx.SCISSOR_TEST && GL.currentContext.presentState)
                GL.currentContext.presentState.scissor = ${method === 'enable'};
        };`);
    }
    replace('objectTable[id]=buffer', `objectTable[id]=buffer;
        if (objectTable === GL.framebuffers) GL.currentContext.presentState?.owned.add(buffer);
    `);
    replace('GLctx.bindFramebuffer(target,framebuffer?GL.framebuffers[framebuffer]:GL.currentContext.defaultFbo)', `
        const {defaultFbo, presentState} = GL.currentContext;
        const fbo = framebuffer ? GL.framebuffers[framebuffer] : defaultFbo;
        GLctx.bindFramebuffer(target, fbo);
        if (!presentState || (fbo && fbo !== defaultFbo && !presentState.owned.has(fbo))) return;
        if (target === GLctx.FRAMEBUFFER || target === GLctx.READ_FRAMEBUFFER) presentState.read = fbo ?? null;
        if (target === GLctx.FRAMEBUFFER || target === GLctx.DRAW_FRAMEBUFFER) presentState.draw = fbo ?? null;
    `);
    replace('GLctx.deleteFramebuffer(framebuffer);', `GLctx.deleteFramebuffer(framebuffer);
        const state = GL.currentContext.presentState;
        if (state?.read === framebuffer) state.read = null;
        if (state?.draw === framebuffer) state.draw = null;
    `);

    const save = 'var prevScissorTest=gl.getParameter(3089);if(prevScissorTest)gl.disable(3089);var prevFbo=gl.getParameter(36006);';
    replace(save + nativeBlit, `if (context.presentState) {
        const {read, draw, scissor} = context.presentState;
        if (scissor) gl.disable(gl.SCISSOR_TEST);
        try {`);
    replace('}else{gl.bindFramebuffer(36160,null);', `
        } finally {
            gl.bindFramebuffer(gl.READ_FRAMEBUFFER, read);
            gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, draw);
            if (scissor) gl.enable(gl.SCISSOR_TEST);
        }
        return;
    }else{${save}gl.bindFramebuffer(36160,null);`);
    return source;
}

if (require.main === module) {
    if (process.argv.length !== 4) throw Error('Usage: node present.cjs INPUT.js OUTPUT.js');
    fs.writeFileSync(process.argv[3], present(fs.readFileSync(process.argv[2], 'utf8')));
}
module.exports = present;
