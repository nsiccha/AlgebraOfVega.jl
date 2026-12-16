// Legend symbol browser checks (snag `embedded-a-vega-646b8216`): a hand-written
// Vega-Lite spec embedded through AoV.embed draws the legend bare vegaEmbed
// draws. AoV's keyed highlight gives every layer without an opacity encoding a
// dimming condition. With no else value there, Vega-Lite drew a filled mark's
// shape or size legend with NaN fill opacity: the labels without a symbol.
// Each case is embedded both ways; the AoV legend must match the bare one
// symbol by symbol and paint every symbol, and its marks must keep the bare
// opacity and dim to 15 % of it under AoV.highlight.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms || 10));
    const rows = [
        {g: 'a', h: 'u', x: 1, y: 1, z: 1}, {g: 'b', h: 'v', x: 2, y: 2, z: 2},
        {g: 'c', h: 'u', x: 3, y: 1, z: 3}, {g: 'a', h: 'v', x: 2, y: 3, z: 4},
        {g: 'b', h: 'u', x: 3, y: 3, z: 5}, {g: 'c', h: 'v', x: 1, y: 2, z: 6}];
    const xy = {x: {field: 'x', type: 'quantitative'}, y: {field: 'y', type: 'quantitative'}};
    const color = {field: 'g', type: 'nominal'};
    const unit = (mark, encoding, extra) => Object.assign({width: 240, height: 120, data: {values: rows},
        mark, encoding: Object.assign({}, xy, encoding)}, extra || {});
    const filled = {type: 'point', filled: true};
    // name, spec, the opacity Vega-Lite draws the marks at, and whether the
    // legend is drawn at that opacity rather than as bare vegaEmbed draws it.
    // Bare Vega-Lite draws the legend of marks whose opacity a config sets at
    // full strength; any opacity condition makes it read the encoding's
    // largest value instead, so under AoV that legend follows the marks.
    const cases = [
        // The reported spec: one legend, colour and shape on one field.
        ['filled-same', unit(filled, {color, shape: {field: 'g', type: 'nominal'}}), 0.7],
        // A size legend beside the colour one.
        ['filled-size', unit(filled, {color, size: {field: 'z', type: 'quantitative'}}), 0.7],
        ['filled-shape-other', unit(filled, {color, shape: {field: 'h', type: 'nominal'}}), 0.7],
        // Drawn before the fix too: outlined symbols, and a colour legend alone.
        ['unfilled-same', unit({type: 'point'}, {color, shape: {field: 'g', type: 'nominal'}}), 0.7],
        ['filled-color', unit(filled, {color}), 0.7],
        // The opacity a spec sets for its marks, wherever Vega-Lite reads it.
        ['config-point', unit(filled, {color, shape: {field: 'g', type: 'nominal'}},
            {config: {point: {opacity: 0.4}}}), 0.4, true],
        ['config-mark', unit(filled, {color, shape: {field: 'g', type: 'nominal'}},
            {config: {mark: {opacity: 0.6}}}), 0.6, true],
        ['config-style', unit(Object.assign({style: 'dots'}, filled), {color, shape: {field: 'g', type: 'nominal'}},
            {config: {point: {opacity: 0.4}, style: {dots: {opacity: 0.3}}}}), 0.3, true],
        ['mark-opacity', unit(Object.assign({opacity: 0.5}, filled), {color, shape: {field: 'g', type: 'nominal'}}), 0.5],
        // Points under an aggregate: Vega-Lite's default is 1 there.
        ['aggregate', unit(filled, {color, shape: {field: 'g', type: 'nominal'},
            y: {field: 'y', type: 'quantitative', aggregate: 'mean'}}), 1]];

    async function ready(id, previous) {
        for (let i = 0; i < 300; i++) {
            const view = AoV.views[id];
            if (view && view !== previous && !AoV._inFlight[id]) return view;
            await pause();
        }
        throw new Error(id + ': embed did not complete');
    }
    // A scenegraph item's position on its view's canvas: its bounds' centre
    // plus its ancestor groups' offsets, the view's origin and its padding.
    function centre(view, item) {
        let x = (item.bounds.x1 + item.bounds.x2) / 2, y = (item.bounds.y1 + item.bounds.y2) / 2;
        for (let g = item.mark.group; g; g = g.mark && g.mark.group) { x += g.x || 0; y += g.y || 0; }
        const origin = view.origin(), pad = view.padding();
        return [x + origin[0] + pad.left, y + origin[1] + pad.top];
    }
    function symbols(view, role) {
        const out = [];
        (function walk(item) {
            if (item.mark && item.mark.marktype === 'symbol' && item.mark.role === role && item.datum) out.push(item);
            (item.items || []).forEach(walk);
        })(view.scenegraph().root);
        return out;
    }
    const alpha = s => (s.opacity == null ? 1 : s.opacity) * (s.fillOpacity == null ? 1 : s.fillOpacity);
    const rgba = c => c == null ? c : AoV._cssRGBA(c) || c;
    const look = s => ({shape: s.shape, fill: rgba(s.fill), alpha: +alpha(s).toFixed(4)});
    // Whether the canvas has paint inside the item's box, its outline
    // included (the page behind an AoV plot shows through its transparent
    // background).
    function painted(id, view, item) {
        const canvas = document.getElementById(id).querySelector('canvas');
        if (!canvas) return false;
        const scale = canvas.width / canvas.getBoundingClientRect().width;
        const [x, y] = centre(view, item);
        const r = Math.min(item.bounds.x2 - item.bounds.x1, item.bounds.y2 - item.bounds.y1) / 2;
        const x0 = Math.round((x - r) * scale), y0 = Math.round((y - r) * scale), n = Math.max(1, Math.round(2 * r * scale));
        const px = canvas.getContext('2d').getImageData(x0, y0, n, n).data;
        for (let i = 3; i < px.length; i += 4) if (px[i] > 0) return true;
        return false;
    }
    function legendDrawn(id, view, label) {
        const legend = symbols(view, 'legend-symbol');
        check(legend.length > 0, label + ': no legend symbols');
        legend.forEach((s, i) => {
            check(Number.isFinite(alpha(s)) && alpha(s) > 0,
                label + ': legend symbol ' + i + ' has opacity ' + s.opacity + ', fill opacity ' + s.fillOpacity);
            check(painted(id, view, s), label + ': legend symbol ' + i + ' (' + s.shape + ') is not painted');
        });
        return legend;
    }
    const markOpacity = view => symbols(view, 'mark').map(s =>
        ({g: s.datum.g, opacity: +(s.opacity == null ? 1 : s.opacity).toFixed(4)}));

    try {
        const box = document.createElement('div');
        document.body.append(box);
        for (const [name, spec, base, followsMarks] of cases) {
            const bareId = 'lsy-' + name + '-bare', aovId = 'lsy-' + name;
            for (const id of [bareId, aovId]) {
                const el = document.createElement('div');
                el.id = id;
                el.style.width = '440px';
                box.append(el);
            }
            // Compare symbol rendering with the same category colors on both sides.
            // host_theme.js checks the palette itself.
            const {range} = AoV.hostThemeConfig(document.getElementById(aovId));
            const bare = (await vegaEmbed('#' + bareId, structuredClone(spec), {actions: false, config: {range}})).view;
            AoV.embed(aovId, structuredClone(spec), {actions: false});
            let view = await ready(aovId);
            await pause(50);
            view = AoV.views[aovId];
            await view.runAsync();

            const want = symbols(bare, 'legend-symbol').map(look)
                .map(s => followsMarks ? Object.assign(s, {alpha: base}) : s);
            const got = legendDrawn(aovId, view, name).map(look);
            check(JSON.stringify(got) === JSON.stringify(want),
                name + ': legend symbols ' + JSON.stringify(got) + ', bare vegaEmbed draws ' + JSON.stringify(want));

            const bareMarks = markOpacity(bare), marks = markOpacity(view);
            check(bareMarks.length === rows.length && bareMarks.every(m => m.opacity === base),
                name + ': bare vegaEmbed draws its marks at ' + JSON.stringify(bareMarks) + ', not ' + base);
            check(JSON.stringify(marks) === JSON.stringify(bareMarks),
                name + ': marks at ' + JSON.stringify(marks) + ', bare vegaEmbed draws ' + JSON.stringify(bareMarks));

            // A highlight dims the other marks to 15 % of their opacity and
            // leaves the legend as it was.
            AoV.highlight(aovId, {g: 'a'});
            await pause();
            await view.runAsync();
            const lit = markOpacity(view);
            check(lit.length === rows.length && lit.every(m => m.opacity === +(m.g === 'a' ? base : 0.15 * base).toFixed(4)),
                name + ': highlighted marks at ' + JSON.stringify(lit) + ', expected ' + base + ' and ' + 0.15 * base);
            check(JSON.stringify(symbols(view, 'legend-symbol').map(look)) === JSON.stringify(got),
                name + ': the highlight changed the legend symbols');
            AoV.clearHighlight(aovId);
            await pause();
            await view.runAsync();
            check(JSON.stringify(markOpacity(view)) === JSON.stringify(bareMarks), name + ': clearing the highlight did not restore the marks');
        }

        // Figures AoV lowers itself (`vdraw`), named by the page.
        for (const id of window.AOV_LSY_GENERATED || []) {
            const view = await ready(id);
            await pause(50);
            await AoV.views[id].runAsync();
            legendDrawn(id, AoV.views[id], id);
        }
    } catch (error) {
        failures.push(error.stack || String(error));
    }
    const result = document.createElement('pre');
    result.id = 'aov-legend-symbols-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.append(result);
    document.title = failures.length ? 'FAIL' : 'PASS';
})();
