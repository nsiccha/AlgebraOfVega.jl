// Panels with their own categories on an unlinked axis, drawn without a size
// for it (snag `draw-a-facet-wit-6de8ed85`): every panel is as high (wide) as
// its categories need, the pointer finds the nearest point of its panel, and
// both still hold after new rows gave a panel more categories.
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
    const show = v => JSON.stringify(v);
    const STEP = 20;

    // The panels, each with its size, its points and its overlay's shapes.
    function panels(view) {
        const out = [];
        (function walk(item, dx, dy, panel) {
            (item.items || []).forEach(mark => (mark.items || []).forEach(it => {
                const x = dx + (it.x || 0), y = dy + (it.y || 0);
                if (mark.marktype === 'group') {
                    const cell = /(^|_)cell$/.test(mark.name || '');
                    const own = cell ? {w: it.width, h: it.height, points: [], overlay: []} : panel;
                    if (cell) out.push(own);
                    walk(it, x, y, own);
                } else if (panel && /voronoi$/.test(mark.name || '')) panel.overlay.push(it.path);
                else if (panel && mark.marktype === 'symbol' && mark.role === 'mark') panel.points.push({x, y, aim: it.x < panel.w / 2 ? 4 : -4, datum: it.datum});
            }));
        })(view.scenegraph().root.items[0], 0, 0, null);
        return out;
    }
    // Hovers 4 px above and beside each point, on the side of the panel's middle,
    // and counts the points selected.
    async function hovered(root, view, points) {
        const surface = root.querySelector('canvas, svg'), box = surface.getBoundingClientRect();
        const origin = view.origin(), pad = view.padding();
        let hits = 0;
        for (const p of points) {
            const opts = {bubbles: true, cancelable: true, pointerId: 1, isPrimary: true, pointerType: 'mouse',
                clientX: box.left + origin[0] + pad.left + p.x + p.aim, clientY: box.top + origin[1] + pad.top + p.y - 4};
            surface.dispatchEvent(new PointerEvent('pointermove', opts));
            surface.dispatchEvent(new MouseEvent('mousemove', opts));
            await view.runAsync();
            const picked = view.data('hover_nearest_store');
            if (picked.length === 1 && picked[0]._vgsid_ === p.datum._vgsid_) hits++;
        }
        return hits;
    }
    // `sizes` counts each panel's categories; null: the page sets one size for all.
    // Only a figure of one mark has the nearest-point hover (`nearest`).
    async function checkFigure(id, view, sizes, dim, nearest = true) {
        const root = document.getElementById(id), found = panels(view);
        const got = found.map(p => Math.round(p[dim])).sort((a, b) => a - b);
        const points = found.flatMap(p => p.points);
        const hits = nearest ? await hovered(root, view, points) : null;
        samples[id] = {got, points: points.length, hits};
        check(sizes ? show(got) === show(sizes.map(n => n * STEP).sort((a, b) => a - b))
                    : got.length === 3 && got[0] > 0 && got[0] === got[2], id + ': panel sizes ' + show(got));
        if (!nearest) return check(points.length > 0, id + ': no points');
        check(points.length > 0 && hits === points.length, id + ': ' + hits + ' of ' + points.length + ' points hovered');
        found.forEach((p, k) => {
            check(p.overlay.length === p.points.length && p.overlay.every(Boolean),
                id + ' panel ' + k + ': ' + p.overlay.filter(Boolean).length + ' overlay shapes for ' + p.points.length + ' points');
            p.points.forEach(q => check(isFinite(q.x) && isFinite(q.y), id + ' panel ' + k + ': a point has no place'));
        });
    }

    try {
        const once = [8, 6, 4], twice = [8, 8, 6, 6, 4, 4];
        await checkFigure('fcs-grid', await runtimeView('fcs-grid'), twice, 'h');
        await checkFigure('fcs-row', await runtimeView('fcs-row'), once, 'h');
        await checkFigure('fcs-col', await runtimeView('fcs-col'), once, 'h');
        await checkFigure('fcs-wrap', await runtimeView('fcs-wrap'), once, 'h');
        // AoV fits the panels' widths to the page, whatever their categories.
        await checkFigure('fcs-x', await runtimeView('fcs-x'), null, 'w');
        // A reference line, a dot in the column's name and a colour bar change nothing.
        await checkFigure('fcs-dotted', await runtimeView('fcs-dotted'), once, 'h');
        await checkFigure('fcs-bar', await runtimeView('fcs-bar'), once, 'h');
        await checkFigure('fcs-reference', await runtimeView('fcs-reference'), once, 'h', false);
        await checkFigure('fcs-everything', await runtimeView('fcs-everything'), once, 'h', false);
        await checkFigure('fcs-linked', await runtimeView('fcs-linked'), [8, 8, 8], 'h');
        await checkFigure('fcs-sized', await runtimeView('fcs-sized'), [4.5, 4.5, 4.5], 'h');
        await checkFigure('fcs-bare', await ready(() => window.aovBareViews && window.aovBareViews['fcs-bare'], 'fcs-bare'), once, 'h');

        // A text layer without a y stands halfway down its panel's categories.
        const texts = [];
        (function walk(item) {
            (item.items || []).forEach(mark => (mark.items || []).forEach(it => {
                if (mark.marktype === 'text' && mark.role === 'mark') texts.push(it.y);
                if (mark.marktype === 'group') walk(it);
            }));
        })((await runtimeView('fcs-text')).scenegraph().root.items[0]);
        samples['fcs-text'] = texts;
        check(show(texts) === show(once.map(n => n * STEP / 2)), 'fcs-text: texts at ' + show(texts));

        // Three more lines in panel C: it grows, and its new points answer too.
        const more = [9, 10, 11].map(c => ({name: 'C', season: 'Spring', line: 'line ' + c, x: 0.5}));
        ['A', 'B', 'C'].forEach((name, i) => ['Spring', 'Summer'].forEach((season, j) => {
            for (let c = 1; c <= 8 - 2 * i; c++) {
                more.push({name, season, line: 'line ' + c, x: 0.1 * (i + 1) + 0.3 * (j + 1) + 0.05 * c});
            }
        }));
        AoV.updateData('fcs-row', more);
        await wait(300);
        await checkFigure('fcs-row', await runtimeView('fcs-row'), [8, 6, 7], 'h');

        samples.errors = window.AOV_ERRORS.slice();
        check(window.AOV_ERRORS.length === 0, 'console errors or warnings: ' + show(window.AOV_ERRORS));
    } catch (e) {
        failures.push('driver error: ' + (e && e.stack || e));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-facet-cell-size-results';
    pre.textContent = JSON.stringify({checks, failures, samples});
    document.body.appendChild(pre);
})();
