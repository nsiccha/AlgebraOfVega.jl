// Browser interactions shared by the row, wrap and axis title fixtures.
async function checkPanels(run) {
    const failures = [], samples = {};
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const sleep = ms => new Promise(r => setTimeout(r, ms));
    async function ready(id, previous) {
        for (let i = 0; i < 500; i++) {
            const view = AoV.views[id];
            if (view && view !== previous && !AoV._inFlight[id]) return view;
            await sleep(10);
        }
        throw new Error(id + ': embed did not complete');
    }
    // Scenegraph items matching `pred`, at a line or area point's own x and y,
    // else their centre, in view coordinates.
    function items(view, pred) {
        const out = [];
        (function walk(item, dx, dy) {
            if (item.mark && pred(item)) {
                const b = item.bounds, path = ['line', 'area', 'trail'].includes(item.mark.marktype);
                out.push({item, x: dx + (path ? item.x : (b.x1 + b.x2) / 2), y: dy + (path ? item.y : (b.y1 + b.y2) / 2)});
            }
            const gx = item.mark && item.mark.marktype === 'group' ? dx + (item.x || 0) : dx;
            const gy = item.mark && item.mark.marktype === 'group' ? dy + (item.y || 0) : dy;
            (item.items || []).forEach(child => walk(child, gx, gy));
        })(view.scenegraph().root, 0, 0);
        return out;
    }
    const axisTitles = view => items(view, it => it.mark.role === 'axis-title').map(t => t.item.text).filter(Boolean);
    const surface = id => document.querySelector('#' + id + ' canvas, #' + id + ' svg');
    function pointerAt(id, at) {
        const view = AoV.views[id], rect = surface(id).getBoundingClientRect();
        const origin = view.origin(), pad = view.padding();
        const opts = {bubbles: true, cancelable: true, pointerId: 1, isPrimary: true, pointerType: 'mouse',
            clientX: rect.left + origin[0] + pad.left + at.x, clientY: rect.top + origin[1] + pad.top + at.y};
        surface(id).dispatchEvent(new PointerEvent('pointermove', opts));
        surface(id).dispatchEvent(new MouseEvent('mousemove', opts));
    }
    function leave(id) {
        surface(id).dispatchEvent(new PointerEvent('pointerout', {bubbles: true, pointerId: 1, pointerType: 'mouse'}));
        surface(id).dispatchEvent(new MouseEvent('mouseout', {bubbles: true}));
        document.getElementById(id).dispatchEvent(new PointerEvent('pointerleave', {pointerId: 1, pointerType: 'mouse'}));
    }
    async function shownCells() {
        for (let i = 0; i < 50; i++) {
            const el = document.getElementById('vg-tooltip-element');
            if (el && el.classList.contains('visible'))
                return [...document.querySelectorAll('#vg-tooltip-element td, #vg-tooltip-element th')].map(e => e.textContent);
            await sleep(10);
        }
        return null;
    }
    function box(id) {
        const b = document.querySelector('#' + id + ' .aov-readout');
        return b && b.style.display !== 'none' ? b.innerText.split('\n').map(s => s.trim()).filter(Boolean) : null;
    }
    // The y scale type of each panel, in display order.
    function yTypes(view) {
        const out = [];
        for (let k = 0; ; k++) {
            let s = null;
            try { s = view.scale('concat_' + k + '_y'); } catch (e) { /* no such panel */ }
            if (!s) break;
            out.push(s.type);
        }
        return out;
    }
    const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

    try {
        await run({samples, check, sleep, ready, items, axisTitles, surface, pointerAt,
            leave, shownCells, box, yTypes, same});
        if (window.AOV_LOG) {
            samples.errors = window.AOV_ERRORS.slice();
            check(!samples.errors.length, 'console errors or warnings: ' + JSON.stringify(samples.errors));
        }
    } catch (e) {
        failures.push(String(e && e.stack || e));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-panel-results';
    pre.textContent = JSON.stringify({checks, failures, samples});
    document.body.appendChild(pre);
}
