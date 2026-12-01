// Facet cells zoom their own unlinked axes (todo `1savhay`, decision
// `1aql22j`). In a facet with `linkxaxes`/`linkyaxes=:none`, a wheel or a
// drag over one panel moves that panel's unlinked axes only, an axis the
// panels share still moves in every panel, and a double-click resets every
// panel. The frame clip follows the zoomed cell, `aov_cell_zoom` changes with
// each cell zoom, a legend selection (`legend_zoom`) replaces a cell's own
// zoom, and the bare `to_html(spec)` embed zooms its cells the same way.
(async function () {
    const failures = [], samples = {};
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
    async function ready(get, what) {
        for (let i = 0; i < 500; i++) {
            const view = get();
            if (view) return view;
            await wait(10);
        }
        throw new Error(what + ': embed did not complete');
    }
    const runtimeView = id => ready(() => !AoV._inFlight[id] && AoV.views[id], id);
    const bareView = id => ready(() => window.aovBareViews && window.aovBareViews[id], id);
    const show = v => JSON.stringify(v);

    // The facet cells in view coordinates, each with its x and y domain: the
    // cell's own scale (`child_x`) when the axis is unlinked, else the
    // figure's shared one.
    function cells(view) {
        const out = [];
        (function find(mark, dx, dy) {
            (mark.items || []).forEach(it => {
                if (mark.marktype !== 'group') return;
                const gx = dx + (it.x || 0), gy = dy + (it.y || 0);
                if (/(^|_)cell$/.test(mark.name || '')) {
                    const own = (it.context && it.context.scales) || {};
                    const domain = ch => {
                        const name = Object.keys(own).find(k => k.endsWith('_' + ch));
                        const num = v => typeof v === 'number' || v instanceof Date ? +v : v;
                        if (name) return own[name].value.domain().map(num);
                        try { return view.scale(ch).domain().map(num); } catch (e) { return null; }
                    };
                    out.push({item: it, x: gx, y: gy, w: it.width, h: it.height,
                        x_own: Object.keys(own).some(k => k.endsWith('_x')),
                        y_own: Object.keys(own).some(k => k.endsWith('_y')),
                        domain: {x: domain('x'), y: domain('y')}});
                    return;
                }
                (it.items || []).forEach(m => find(m, gx, gy));
            });
        })(view.scenegraph().root, 0, 0);
        return out;
    }
    const domains = view => cells(view).map(c => c.domain);
    // How each cell's data marks are cut: 'none' at rest; 'path' or 'frame' once zoomed.
    const clipKind = c => typeof c === 'function' ? 'path' : c === true ? 'frame' : c === false || c === undefined ? 'none' : String(c);
    function clips(view) {
        return cells(view).map(c => {
            const kinds = new Set();
            (function walk(item) {
                (item.items || []).forEach(m => {
                    if (/marks$/.test(m.name || '')) kinds.add(clipKind(m.clip));
                    if (m.marktype === 'group') (m.items || []).forEach(walk);
                });
            })(c.item);
            return [...kinds].sort().join('+');
        });
    }
    const span = d => d[1] - d[0];
    // Equal domains: numbers to 1e-9, categories exactly.
    const same = (a, b) => !!a && !!b && a.length === b.length &&
        a.every((v, i) => typeof v === 'number' && typeof b[i] === 'number' ? Math.abs(v - b[i]) < 1e-9 : v === b[i]);
    const narrower = (a, b) => !!a && !!b && span(b) < 0.95 * span(a);
    const moved = (a, b) => !!a && !!b && !same(a, b);

    function at(el, view, cell) {
        const canvas = el.querySelector('canvas'), r = canvas.getBoundingClientRect();
        const o = view.origin(), p = view.padding();
        return {canvas, opts: {bubbles: true, cancelable: true, pointerId: 1, isPrimary: true, pointerType: 'mouse',
            clientX: r.left + o[0] + p.left + cell.x + cell.w / 2, clientY: r.top + o[1] + p.top + cell.y + cell.h / 2}};
    }
    async function settle(view) { await wait(250); await view.runAsync(); }
    // Vega sends a wheel to the item the last pointer move found.
    async function wheel(el, view, k) {
        const {canvas, opts} = at(el, view, cells(view)[k]);
        canvas.dispatchEvent(new PointerEvent('pointermove', opts));
        canvas.dispatchEvent(new MouseEvent('mousemove', opts));
        canvas.dispatchEvent(new WheelEvent('wheel', Object.assign({deltaY: -300, deltaMode: 0}, opts)));
        await settle(view);
    }
    async function drag(el, view, k) {
        const {canvas, opts} = at(el, view, cells(view)[k]);
        const to = Object.assign({}, opts, {clientX: opts.clientX + 30, clientY: opts.clientY + 20, buttons: 1});
        canvas.dispatchEvent(new PointerEvent('pointermove', opts));
        canvas.dispatchEvent(new PointerEvent('pointerdown', Object.assign({}, opts, {buttons: 1})));
        canvas.dispatchEvent(new PointerEvent('pointermove', Object.assign({}, opts, {clientX: opts.clientX + 15, clientY: opts.clientY + 10, buttons: 1})));
        canvas.dispatchEvent(new PointerEvent('pointermove', to));
        canvas.dispatchEvent(new PointerEvent('pointerup', to));
        await settle(view);
    }
    async function reset(el, view) {
        const {canvas, opts} = at(el, view, cells(view)[0]);
        canvas.dispatchEvent(new PointerEvent('pointermove', opts));
        canvas.dispatchEvent(new MouseEvent('dblclick', opts));
        await settle(view);
    }
    const signal = (view, name) => { try { return view.signal(name); } catch (e) { return undefined; } };

    // One figure: a wheel over panel 0, a reset, a drag over panel 1, a
    // wheel over panel 0 on top of it, a reset. `own` names the axes the
    // panels do not share; every other zoomed axis moves in every panel.
    async function figure(id, view, el, own, zoomed, bare) {
        const rest = domains(view), n = rest.length;
        samples[id] = {rest};
        check(n >= 2, id + ': panels drawn: ' + n);
        check(cells(view).every(c => own.every(ch => c[ch + '_own'])), id + ': every panel holds its own ' + own.join(', ') + ' scale');
        // The panels' own ranges differ.
        own.forEach(ch => check(rest.some((d, i) => i > 0 && !same(d[ch], rest[0][ch])), id + ': panel ' + ch + ' ranges differ: ' + show(rest)));
        check(clips(view).every(c => c === 'none'), id + ': unclipped at rest: ' + clips(view));
        const tick0 = signal(view, 'aov_cell_zoom');
        if (!bare) check(tick0 === 0, id + ': aov_cell_zoom at rest: ' + tick0);

        await wheel(el, view, 0);
        const w = domains(view);
        samples[id].wheel = w;
        own.forEach(ch => {
            check(narrower(rest[0][ch], w[0][ch]), id + ' wheel: panel 0 ' + ch + ' zoomed ' + show(rest[0][ch]) + ' -> ' + show(w[0][ch]));
            for (let i = 1; i < n; i++) check(same(rest[i][ch], w[i][ch]), id + ' wheel: panel ' + i + ' ' + ch + ' moved ' + show(rest[i][ch]) + ' -> ' + show(w[i][ch]));
        });
        zoomed.filter(ch => own.indexOf(ch) === -1).forEach(ch => {
            for (let i = 0; i < n; i++) check(narrower(rest[i][ch], w[i][ch]), id + ' wheel: shared ' + ch + ' did not zoom in panel ' + i);
        });
        const cut = clips(view);
        check(cut[0] !== 'none', id + ' wheel: panel 0 is not cut at its frame: ' + cut);
        if (zoomed.every(ch => own.indexOf(ch) !== -1)) {
            check(cut.slice(1).every(c => c === 'none'), id + ' wheel: other panels are cut: ' + cut);
        }
        if (!bare) check(signal(view, 'aov_cell_zoom') > tick0, id + ' wheel: aov_cell_zoom did not change');

        await reset(el, view);
        check(domains(view).every((d, i) => same(d.x, rest[i].x) && same(d.y, rest[i].y)), id + ' reset: ' + show(domains(view)));
        check(clips(view).every(c => c === 'none'), id + ' reset: unclipped again: ' + clips(view));

        await drag(el, view, 1);
        const dr = domains(view);
        samples[id].drag = dr;
        own.forEach(ch => {
            for (let i = 0; i < n; i++) {
                if (i === 1) continue;
                check(same(rest[i][ch], dr[i][ch]), id + ' drag: panel ' + i + ' ' + ch + ' moved ' + show(rest[i][ch]) + ' -> ' + show(dr[i][ch]));
            }
        });
        check(own.some(ch => moved(rest[1][ch], dr[1][ch])), id + ' drag: panel 1 did not pan: ' + show(dr[1]));
        // Zooming panel 0 now keeps panel 1's pan.
        await wheel(el, view, 0);
        const both = domains(view);
        own.forEach(ch => {
            check(narrower(rest[0][ch], both[0][ch]), id + ' wheel after drag: panel 0 ' + ch + ' did not zoom');
            check(same(dr[1][ch], both[1][ch]), id + ' wheel after drag: panel 1 ' + ch + ' lost its pan');
        });
        await reset(el, view);
        check(domains(view).every((d, i) => same(d.x, rest[i].x) && same(d.y, rest[i].y)), id + ' final reset: ' + show(domains(view)));
    }

    try {
        await figure('fc-forest', await runtimeView('fc-forest'), document.getElementById('fc-forest'), ['x'], ['x']);
        await figure('fc-col', await runtimeView('fc-col'), document.getElementById('fc-col'), ['y'], ['x', 'y']);
        await figure('fc-wrap', await runtimeView('fc-wrap'), document.getElementById('fc-wrap'), ['x', 'y'], ['x', 'y']);
        await figure('fc-bare', await bareView('fc-bare'), document.getElementById('fc-bare'), ['x', 'y'], ['x', 'y'], true);

        // Linked axes: every panel zooms together, as before.
        const linked = await runtimeView('fc-linked'), lel = document.getElementById('fc-linked');
        const lrest = domains(linked);
        check(cells(linked).every(c => !c.x_own && !c.y_own), 'fc-linked: panels share their scales');
        check(signal(linked, 'aov_cell_zoom') === undefined, 'fc-linked: no cell zoom signal');
        await wheel(lel, linked, 0);
        const lw = domains(linked);
        check(lw.every((d, i) => narrower(lrest[i].x, d.x) && narrower(lrest[i].y, d.y)), 'fc-linked: every panel zoomed: ' + show(lw));
        await reset(lel, linked);

        // A legend selection replaces a panel's own zoom (legend_zoom).
        const lz = await runtimeView('fc-legend'), zel = document.getElementById('fc-legend');
        const zrest = domains(lz);
        await wheel(zel, lz, 0);
        const zw = domains(lz);
        check(narrower(zrest[0].x, zw[0].x), 'fc-legend wheel: panel 0 did not zoom');
        check(same(zrest[1].x, zw[1].x), 'fc-legend wheel: panel 1 moved');
        lz.signal('legend_selection_g_legend', 'A');
        await settle(lz);
        const z = signal(lz, 'aov_legend_zoom');
        const zs = domains(lz);
        samples['fc-legend'] = {rest: zrest, wheel: zw, legend: zs, zoom: z};
        check(!!z, 'fc-legend A: no legend zoom');
        const values = z ? Object.values(z) : [];
        check(zs.every(d => values.some(v => same(v, d.x))),
            'fc-legend A: a panel kept the reader zoom instead of the legend zoom: ' + show(zs) + ' vs ' + show(z));
        await reset(zel, lz);

        samples.errors = window.AOV_ERRORS.slice();
        check(window.AOV_ERRORS.length === 0, 'console errors or warnings: ' + show(window.AOV_ERRORS));
    } catch (e) {
        failures.push('driver error: ' + (e && e.stack || e));
    }

    const pre = document.createElement('pre');
    pre.id = 'aov-facet-cell-zoom-results';
    pre.textContent = JSON.stringify({checks, failures, samples});
    document.body.appendChild(pre);
})();
