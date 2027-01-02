// Interact with a drawn plot in view coordinates. The readout test also
// exercises a pointer leaving without a corresponding mouseout.
function plotBrowser({mouseOut = true, pathPoints = true} = {}) {
    const sleep = (ms = 10) => new Promise(r => setTimeout(r, ms));
    async function ready(id, previous) {
        for (let i = 0; i < 500; i++) {
            const view = AoV.views && AoV.views[id];
            if (view && view !== previous && !AoV._inFlight[id] && !(AoV._adopting || {})[id]) return view;
            await sleep(10);
        }
        throw new Error(id + ': embed did not complete');
    }
    // Scenegraph items matching `pred`, at a line or area point's own x and y,
    // else their centre, in view coordinates. Click and tooltip tests
    // use each mark's bounding box even for paths.
    function items(view, pred) {
        const out = [];
        (function walk(item, dx, dy) {
            if (item.mark && pred(item)) {
                const b = item.bounds, path = pathPoints && ['line', 'area', 'trail'].includes(item.mark.marktype);
                out.push({item, x: dx + (path ? item.x : (b.x1 + b.x2) / 2), y: dy + (path ? item.y : (b.y1 + b.y2) / 2),
                    x1: dx + b.x1, x2: dx + b.x2, y1: dy + b.y1, y2: dy + b.y2});
            }
            const gx = item.mark && item.mark.marktype === 'group' ? dx + (item.x || 0) : dx;
            const gy = item.mark && item.mark.marktype === 'group' ? dy + (item.y || 0) : dy;
            (item.items || []).forEach(child => walk(child, gx, gy));
        })(view.scenegraph().root, 0, 0);
        return out;
    }
    function one(view, what, pred) {
        const found = items(view, pred);
        if (found.length !== 1) throw new Error(what + ': expected one scenegraph item, found ' + found.length);
        return found[0];
    }
    const surface = id => document.querySelector('#' + id + ' canvas, #' + id + ' svg');
    // Vega maps a point through the view origin plus its padding.
    function client(id, at, view = AoV.views[id]) {
        const rect = surface(id).getBoundingClientRect(), origin = view.origin(), pad = view.padding();
        return {x: rect.left + origin[0] + pad.left + at.x, y: rect.top + origin[1] + pad.top + at.y};
    }
    function mouse(clientX, clientY) {
        return {bubbles: true, cancelable: true, clientX, clientY, pointerId: 1, isPrimary: true, pointerType: 'mouse'};
    }
    function moveTo(target, x, y) {
        const opts = mouse(x, y);
        target.dispatchEvent(new PointerEvent('pointermove', opts));
        target.dispatchEvent(new MouseEvent('mousemove', opts));
    }
    function hoverAt(id, at, view) {
        const p = client(id, at, view);
        moveTo(surface(id), p.x, p.y);
    }
    function pointerAt(id, x, y) {
        hoverAt(id, {x, y});
    }
    function clickAt(id, at) {
        const p = client(id, at), opts = mouse(p.x, p.y), target = surface(id);
        target.dispatchEvent(new PointerEvent('pointermove', opts));
        target.dispatchEvent(new PointerEvent('pointerdown', opts));
        target.dispatchEvent(new PointerEvent('pointerup', opts));
        target.dispatchEvent(new MouseEvent('click', opts));
    }
    function out(id) {
        surface(id).dispatchEvent(new PointerEvent('pointerout', {bubbles: true, pointerId: 1, isPrimary: true, pointerType: 'mouse'}));
        if (mouseOut) surface(id).dispatchEvent(new MouseEvent('mouseout', {bubbles: true}));
    }
    function leave(id) {
        out(id);
        document.getElementById(id).dispatchEvent(new PointerEvent('pointerleave', {pointerId: 1, pointerType: 'mouse'}));
    }
    function box(id) {
        const b = document.querySelector('#' + id + ' .aov-readout');
        return b && b.style.display !== 'none' ? b.innerText.split('\n').map(s => s.trim()).filter(Boolean) : null;
    }
    return {sleep, ready, items, one, surface, client, moveTo, hoverAt, pointerAt, clickAt, out, leave, box};
}
