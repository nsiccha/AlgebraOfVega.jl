// What the readout drivers (readout_input.mjs, step_readout.mjs) share: the
// page's helpers, and the pointer and keys Chrome itself makes.
export const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
const keys = {ArrowRight: 39, ArrowLeft: 37, ArrowUp: 38, ArrowDown: 40, Home: 36, End: 35, Escape: 27};

export function readoutPage({command, evaluate, waitFor, key}, ids) {
    // Every plot drawn, and the page's helpers in place.
    async function load() {
        await waitFor(`window.AoV && ${JSON.stringify(ids)}.every(id => AoV.views[id] && !AoV._inFlight[id])`);
        await evaluate(`(() => {
            const shown = e => e && e.getBoundingClientRect().height > 0 && getComputedStyle(e).visibility !== 'hidden';
            window.el = id => document.getElementById(id);
            window.frameOf = id => el(id).closest('.aov-plot-area');
            // The one readout or tooltip on the page.
            window.seen = () => [...document.querySelectorAll('.aov-readout, #vg-tooltip-element.visible')].filter(shown)
                .map(e => (e.className === 'aov-readout' ? '' : 'tooltip ') + e.innerText.trim().replace(/\\s+/g, ' ')).join(' + ');
            // What a drag or a brush on the plot would change.
            window.selection = id => JSON.stringify(AoV.views[id].getState({data: () => false,
                signals: n => /^(grid|brush)/.test(n || '')}).signals);
            window.told = []; window.clicks = [];
            document.addEventListener('htmxo:link', e => told.push(e.detail.key));
            document.addEventListener('aov:click', e => clicks.push(e.detail.datum));
        })()`);
    }
    // The plot area of a plot (its first panel) in client coordinates.
    async function plot(id) {
        await evaluate(`el('${id}').scrollIntoView({block: 'center', behavior: 'instant'})`);
        await pause(80);
        return evaluate(`(() => {
            const v = AoV.views['${id}'], f = AoV._readoutFrame(v), s = AoV._readoutScopes(v, AoV._readouts['${id}'].plan || {})[0];
            told.length = clicks.length = 0;
            return {x: f.left + s.x, y: f.top + s.y, w: s.width, h: s.height, page: scrollY, frame: frameOf('${id}').scrollLeft, selection: selection('${id}')};
        })()`);
    }
    const seen = () => evaluate('seen()');
    async function press(name) { await key(name, keys[name]); return seen(); }
    async function focus(id) { const q = await plot(id); await evaluate(`el('${id}').focus()`); return q; }
    const mouse = (type, x, y, rest = {}) => command('Input.dispatchMouseEvent', {type, x, y, button: 'none', buttons: 0, ...rest});
    return {load, plot, seen, press, focus, mouse};
}
