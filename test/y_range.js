// The y range and the x axis line in the browser (test/y_range.jl). Each case
// draws the rows' extent plus its air, not rounded out, with the ticks of the
// pictures, and one x axis line: at y = 0 where the range holds zero above its
// bottom edge, else at the bottom. A new height and new rows move the line and
// the range in the drawn view; each facet row draws its own line; an authored
// `nice` keeps Vega's range. Writes {checks, failures} to
// <pre id="aov-y-range-results">.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, msg) => { checks++; if (!ok) failures.push(msg); };
    const pause = ms => new Promise(r => setTimeout(r, ms));
    async function ready(id, previous) {
        for (let i = 0; i < 800; i++) {
            const v = AoV.views[id];
            if (v && v !== previous && !AoV._inFlight[id]) break;
            await pause(10);
        }
        await pause(150);
        return AoV.views[id];
    }
    const near = (a, b) => a.length === b.length && a.every((v, i) => Math.abs(v - b[i]) <= 1e-9 * Math.max(1, Math.abs(b[i])));
    const close = (a, b) => Math.abs(a - b) <= 0.01;
    // The y domain and ticks, the pixel of y = 0, the plot height, the x
    // axis lines that show and the facet cells' tops, from the drawn view.
    function inspect(view) {
        const y = view.scale('y'), ticks = [], lines = [], cells = [];
        (function walk(node, scale, oy) {
            if (node.marktype !== undefined) {
                if (node.role === 'axis-label' && scale === 'y' && !ticks.length) { node.items.forEach(t => ticks.push(t.datum.value)); return; }
                if (node.role === 'axis-domain') {
                    if (scale === 'x') node.items.forEach(it => { if (it.opacity !== 0) lines.push(oy + (it.y || 0)); });
                    return;
                }
                if (node.name === 'cell') node.items.forEach(it => cells.push(oy + (it.y || 0)));
                (node.items || []).forEach(it => walk(it, node.role === 'axis' && it.datum ? it.datum.scale : scale, oy));
                return;
            }
            (node.items || []).forEach(m => walk(m, scale, oy + (node.y || 0)));
        })(view.scenegraph().root, null, 0);
        let height = null;
        for (const s of ['height', 'child_height']) { try { height = view.signal(s); break; } catch (e) { /* not this one */ } }
        return {domain: y.domain(), ticks: ticks.sort((p, q) => p - q), y0: y(0), height, lines, cells};
    }
    // The line-only copies of the x axis in a plot's compiled Vega.
    const copies = id => {
        let n = 0;
        (function walk(g) {
            (g.axes || []).forEach(a => { if (a.orient === 'bottom' && a.labels === false && a.ticks === false && a.aria === false && a.grid === false) n++; });
            (g.marks || []).forEach(m => { if (m.type === 'group') walk(m); });
        })((AoV._results[id] || {}).vgSpec || {});
        return n;
    };
    const lineAt = (tag, r, where) => {
        const want = (where === 'zero' ? r.y0 : r.height) + 0.5;
        check(r.lines.length === 1 && close(r.lines[0], want),
            tag + ': x axis lines at ' + JSON.stringify(r.lines) + ', want one at ' + want + ' (' + where + ')');
    };

    // A step that throws is a failure; the results are written either way.
    try {
        const cases = window.AOV_Y_CASES;
        const ids = Object.keys(cases).concat(['yr-authored', 'yr-typed', 'yr-rows', 'yr-swap']);
        for (const id of ids) await ready(id);

        // The pictures' ranges, ticks and lines, and the cases around them.
        Object.keys(cases).forEach(id => {
            const view = AoV.views[id], want = cases[id];
            check(!!view, id + ': not drawn');
            if (!view) return;
            const r = inspect(view);
            check(near(r.domain, want.domain), id + ': y domain ' + JSON.stringify(r.domain) + ', want ' + JSON.stringify(want.domain));
            check(near(r.ticks, want.ticks), id + ': y ticks ' + JSON.stringify(r.ticks) + ', the picture draws ' + JSON.stringify(want.ticks));
            lineAt(id, r, want.line);
            // A figure that keeps its line at the bottom has no copy.
            const want_copies = id === 'yr-kept-bottom' ? 0 : 1;
            check(copies(id) === want_copies, id + ': ' + copies(id) + ' line copies of the x axis, want ' + want_copies);
        });

        // An authored `nice` keeps Vega's range.
        for (const id of ['yr-authored', 'yr-typed']) {
            const view = AoV.views[id];
            check(!!view, id + ': not drawn');
            if (!view) continue;
            const r = inspect(view);
            check(near(r.domain, [-0.1, 0.1]), id + ': y domain ' + JSON.stringify(r.domain));
            if (id === 'yr-authored') lineAt(id, r, 'zero');
        }

        // Each facet row draws its line at its zero; none shows under the last.
        const rows = AoV.views['yr-rows'];
        if (rows) {
            const r = inspect(rows);
            check(near(r.domain, window.AOV_Y_ROWS), 'yr-rows: y domain ' + JSON.stringify(r.domain));
            const cells = r.cells.slice().sort((p, q) => p - q), lines = r.lines.slice().sort((p, q) => p - q);
            check(cells.length === 2 && lines.length === 2 && cells.every((c, i) => close(lines[i], c + r.y0 + 0.5)),
                'yr-rows: cells at ' + JSON.stringify(cells) + ', lines at ' + JSON.stringify(lines) + ', zero at ' + r.y0);
        }

        // A new height in the view: the line follows zero.
        const year = AoV.views['yr-year'];
        if (year) {
            const before = inspect(year);
            year.height(300);
            await year.runAsync();
            const r = inspect(year);
            check(r.height === 300 && near(r.domain, before.domain), 'yr-year at 300 px: height ' + r.height + ', domain ' + JSON.stringify(r.domain));
            check(r.y0 > before.y0 + 50, 'yr-year at 300 px: zero at ' + r.y0 + ', was ' + before.y0);
            lineAt('yr-year at 300 px', r, 'zero');
        }

        // New rows in the same view: the range is the new rows' extent with
        // its air, and the line goes to the bottom, where their zero is.
        const held = AoV.views['yr-swap'];
        if (held) {
            lineAt('yr-swap before', inspect(held), 'zero');
            AoV.updateSpec('yr-swap', window.AOV_Y_UPDATE, {actions: false});
            for (let i = 0; i < 200 && inspect(AoV.views['yr-swap']).domain[0] < 0; i++) await pause(10);
            await pause(150);
            const now = AoV.views['yr-swap'], r = inspect(now);
            check(now === held, 'yr-swap: the rows were not swapped into the drawn view');
            check(near(r.domain, window.AOV_Y_AFTER), 'yr-swap after: y domain ' + JSON.stringify(r.domain) + ', want ' + JSON.stringify(window.AOV_Y_AFTER));
            lineAt('yr-swap after', r, 'bottom');
        }
    } catch (e) {
        failures.push('the driver threw: ' + ((e && e.stack) || e));
    }

    const pre = document.createElement('pre');
    pre.id = 'aov-y-range-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
