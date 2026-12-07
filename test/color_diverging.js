// Diverging-colour browser checks (snag `aov-diverging-co-83edb257`, decision
// `1rcay14`): every scheme name AoV lowers to resolves in the vendored Vega;
// `scales(Color=(; mid=0))` draws 0 in the middle colour of the page's
// `--aov-diverging` range, also for values of one sign, on the fill and the seam
// stroke, and follows a theme switch; `colormap=:RdBu` draws Vega's redblue and
// keeps it on a theme switch; a colour-vector colormap is the scale's range; a
// white middle colour is drawn white (RGB mixing, not Vega-Lite's HCL); and
// an animation keeps a diverging scale's domain fixed across its frames.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    async function ready(id) {
        for (let i = 0; i < 400; i++) {
            const view = AoV.views[id];
            if (view && !AoV._inFlight[id]) return view;
            await pause();
        }
        throw new Error(id + ': embed did not complete');
    }
    // Fill and stroke of each drawn heatmap cell, by its value.
    function cells(view) {
        const out = {};
        (function walk(node) {
            if (node.marktype === 'rect' && node.role === 'mark')
                (node.items || []).forEach(it => { out[it.datum.value] = {fill: it.fill, stroke: it.stroke}; });
            (node.items || []).forEach(walk);
        })(view.scenegraph().root);
        return out;
    }
    const fills = view => Object.fromEntries(Object.entries(cells(view)).map(([k, c]) => [k, c.fill]));
    const rgb = s => (/rgb\((\d+), (\d+), (\d+)\)/.exec(s || '') || []).slice(1).map(Number);
    // Wait until `id`'s fills satisfy `ok` (a re-embed after a theme switch).
    async function until(id, ok) {
        let f = null;
        for (let i = 0; i < 400; i++) {
            f = fills(await ready(id));
            if (ok(f)) return f;
            await pause();
        }
        return f;
    }
    const BLUE = 'rgb(0, 0, 255)', GREY = 'rgb(128, 128, 128)', RED = 'rgb(255, 0, 0)';

    try {
        const missing = (window.AOV_SCHEMES || []).filter(n => !vega.scheme(n));
        check(window.AOV_SCHEMES && window.AOV_SCHEMES.length > 60 && missing.length === 0,
            'schemes the vendored Vega does not know: ' + JSON.stringify(missing));

        // Light page: the page's three colours, 0 grey, each side to its end colour.
        const mixed = cells(await ready('dv-mixed'));
        check(mixed['-1'] && mixed['-1'].fill === BLUE, 'dv-mixed: -1 should be the low colour, got ' + JSON.stringify(mixed['-1']));
        check(mixed['0'] && mixed['0'].fill === GREY, 'dv-mixed: 0 should be the middle colour, got ' + JSON.stringify(mixed['0']));
        check(mixed['3'] && mixed['3'].fill === RED, 'dv-mixed: 3 should be the high colour, got ' + JSON.stringify(mixed['3']));
        Object.entries(mixed).forEach(([v, c]) =>
            check(c.stroke === c.fill, 'dv-mixed: the seam stroke of ' + v + ' paints its fill, got ' + JSON.stringify(c)));

        // One sign only: 0 stays the middle colour, so the smallest value is not grey.
        const pos = fills(await ready('dv-positive'));
        const one = rgb(pos['1']);
        check(pos['3'] === RED, 'dv-positive: 3 should be the high colour, got ' + pos['3']);
        check(pos['1'] !== GREY && one.length === 3 && one[0] > one[2], 'dv-positive: 1 lies between grey and red, got ' + pos['1']);

        // An explicit colormap keeps its scheme around the midpoint, page colours aside.
        const rdbu = fills(await ready('dv-rdbu'));
        const lo = rgb(rdbu['-1']), hi = rgb(rdbu['3']), mid = rgb(rdbu['0']);
        check(lo.length === 3 && lo[0] > lo[2], 'dv-rdbu: -1 should be red, got ' + rdbu['-1']);
        check(hi.length === 3 && hi[2] > hi[0], 'dv-rdbu: 3 should be blue, got ' + rdbu['3']);
        check(mid.length === 3 && mid[0] + mid[1] + mid[2] > 600 && rdbu['0'] !== GREY,
            'dv-rdbu: 0 should be redblue\'s light middle, got ' + rdbu['0']);
        check(rdbu['0'] === vega.scheme('redblue')(0.5), 'dv-rdbu: 0 is redblue at 0.5, got ' + rdbu['0'] +
            ' vs ' + vega.scheme('redblue')(0.5));

        // A white middle stays white: Vega-Lite's default HCL mixing gives white no chroma
        // and drew 0 as rgb(255, 178, 123) between blue and red.
        const white = fills(await ready('dv-white'));
        check(white['-1'] === BLUE && white['0'] === 'rgb(255, 255, 255)' && white['3'] === RED,
            'dv-white: a white middle colour is drawn white, got ' + JSON.stringify(white));

        const vec = fills(await ready('dv-vector'));
        check(vec['-3'] === BLUE && vec['0'] === 'rgb(255, 255, 255)' && vec['3'] === RED,
            'dv-vector: a colour vector is the range, got ' + JSON.stringify(vec));

        // Frames: frame 1 holds -1 and 1, frame 2 -3 and 1. The domain is fixed to
        // [-3, 1] over both, so 1 is red in both and -1 is not the low end.
        let f0 = fills(await ready('dv-frames'));
        check(f0['1'] === RED && f0['-1'] && f0['-1'] !== BLUE, 'dv-frames: frame 1 uses the fixed domain, got ' + JSON.stringify(f0));
        await AoV.setFrame('dv-frames', 1);
        const f1 = fills(await ready('dv-frames'));
        check(f1['1'] === RED && f1['-3'] === BLUE, 'dv-frames: frame 2 uses the fixed domain, got ' + JSON.stringify(f1));

        // Dark page: the page's dark colours, with no other change.
        document.documentElement.setAttribute('data-theme', 'dark');
        AoV.refreshTheme();
        const dark = await until('dv-mixed', f => f['0'] === 'rgb(40, 40, 40)');
        check(dark['-1'] === 'rgb(0, 0, 150)' && dark['0'] === 'rgb(40, 40, 40)' && dark['3'] === 'rgb(150, 0, 0)',
            'dv-mixed dark: the dark diverging colours, got ' + JSON.stringify(dark));
        const darkPos = await until('dv-positive', f => f['3'] === 'rgb(150, 0, 0)');
        check(darkPos['3'] === 'rgb(150, 0, 0)', 'dv-positive dark: 3 is the dark high colour, got ' + darkPos['3']);
        const darkRdbu = fills(await ready('dv-rdbu'));
        check(darkRdbu['0'] === rdbu['0'] && darkRdbu['-1'] === rdbu['-1'],
            'dv-rdbu dark: an explicit colormap ignores the page colours, got ' + JSON.stringify(darkRdbu));
        document.documentElement.removeAttribute('data-theme');
        AoV.refreshTheme();
        const back = await until('dv-mixed', f => f['0'] === GREY);
        check(back['0'] === GREY && back['-1'] === BLUE, 'dv-mixed light again, got ' + JSON.stringify(back));
    } catch (e) {
        failures.push(String(e && e.stack || e));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-diverging-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
