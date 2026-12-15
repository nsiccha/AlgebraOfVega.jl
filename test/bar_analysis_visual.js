// Fixed-visual bar-analysis browser checks: `histogram()`, `frequency()` and
// `expectation()` with `visual(; color, alpha)` paint their bars in that colour
// at that opacity, `:ink` follows the page theme (as the reporter's ink density
// line over them does), a literal colour stays, a colour mapping still wins, and
// a histogram without a visual keeps the theme's default first colour.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    const LIGHT = 'rgba(30,40,50,1)', DARK = 'rgba(200,210,220,1)';
    const fixed = {
        'bar-hist-ink': 'ink', 'bar-hist-black': 'black', 'bar-facet-ink': 'ink',
        'bar-freq-ink': 'ink', 'bar-expect-black': 'black', 'bar-reporter-ink': 'ink',
    };
    const ids = [...Object.keys(fixed), 'bar-control', 'bar-mapped'];
    async function ready(id, previous) {
        for (let i = 0; i < 300; i++) {
            const view = AoV.views[id];
            if (view && view !== previous && !AoV._inFlight[id]) return view;
            await pause();
        }
        throw new Error(id + ': embed did not complete');
    }
    function items(view, predicate) {
        const out = [];
        (function walk(item) {
            if (predicate(item)) out.push(item);
            (item.items || []).forEach(walk);
        })(view.scenegraph().root);
        return out;
    }
    const uniq = xs => [...new Set(xs)];
    // Data marks only: plot backgrounds and legend swatches are rects too.
    const dataItems = (view, type) => items(view, i => i.mark?.marktype === type && i.mark.role === 'mark' && i.datum);
    const bars = view => dataItems(view, 'rect');
    function painted(id, view, theme) {
        const want = fixed[id] === 'black' ? 'black' : theme === 'dark' ? DARK : LIGHT;
        const rects = bars(view);
        check(rects.length > 0, theme + ' ' + id + ': no bars drawn');
        const fills = uniq(rects.map(i => i.fill));
        check(fills.length === 1 && fills[0] === want, theme + ' ' + id + ': bar fills ' + JSON.stringify(fills) + ', expected ' + want);
        const opacities = uniq(rects.map(i => i.opacity));
        check(opacities.length === 1 && opacities[0] === 0.35, theme + ' ' + id + ': bar opacities ' + JSON.stringify(opacities));
        if (id === 'bar-reporter-ink') {
            const strokes = uniq(dataItems(view, 'line').map(i => i.stroke));
            check(strokes.length === 1 && strokes[0] === want, theme + ' ' + id + ': line strokes ' + JSON.stringify(strokes) + ', expected ' + want);
        }
    }
    function controls(views, theme) {
        // The default first category colour, which a dark page draws as
        // `_DARK_FIRST` (as `host_theme.js` checks).
        const first = theme === 'dark' ? '#4893e2' : '#4c78a8';
        const plain = uniq(bars(views['bar-control']).map(i => i.fill));
        check(plain.length === 1 && plain[0] === first, theme + ' bar-control: fills ' + JSON.stringify(plain) + ', expected ' + first);
        const mapped = uniq(bars(views['bar-mapped']).map(i => i.fill));
        check(mapped.length === 2 && !mapped.includes('black'), theme + ' bar-mapped: fills ' + JSON.stringify(mapped));
    }

    try {
        const views = {};
        for (const id of ids) views[id] = await ready(id);
        for (const id of Object.keys(fixed)) painted(id, views[id], 'light');
        controls(views, 'light');

        // Dark page: ink follows it, a literal colour stays.
        const before = Object.assign({}, AoV.views);
        document.documentElement.setAttribute('data-theme', 'dark');
        for (const id of ids) views[id] = await ready(id, before[id]);
        for (const id of Object.keys(fixed)) painted(id, views[id], 'dark');
        controls(views, 'dark');
    } catch (error) {
        failures.push(error.stack || String(error));
    }
    const result = document.createElement('pre');
    result.id = 'aov-bar-visual-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.append(result);
    document.title = failures.length ? 'FAIL' : 'PASS';
})();
