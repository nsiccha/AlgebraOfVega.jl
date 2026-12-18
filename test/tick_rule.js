// The tick rule in the browser (test/tick_rule.jl). Each labelled axis of a
// linear scale draws the ticks of the hand-made pictures' rule (`niceTicks`,
// copied below) for its drawn length and its scale's domain; the four reported
// charts draw the pictures' own ticks; the count follows a resize, a new width
// and new rows; and an authored count, a time axis and a category axis keep
// Vega's ticks. Writes {checks, failures} to <pre id="aov-tick-rule-results">.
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
    // The pictures' rule (BayesianRegressionReports explainers/page/plot.js,
    // `multiples` and `niceTicks` without `digits`). The step test allows a
    // relative 1e-9, as the runtime's does, so a span / count that floating
    // point puts a hair above 2 still takes the step 2.
    function multiples(lo, hi, step) {
        const out = [];
        for (let v = Math.ceil(lo / step - 1e-9) * step; v <= hi + step * 1e-9; v += step) out.push(Math.abs(v) < step * 1e-9 ? 0 : v);
        return out;
    }
    function niceTicks(lo, hi, count) {
        if (!(hi > lo)) return [lo];
        const raw = (hi - lo) / count;
        let power = 10 ** Math.floor(Math.log10(raw));
        let m = [1, 2, 5, 10].find(k => k * power >= raw * (1 - 1e-9));
        let ticks = multiples(lo, hi, m * power);
        while (ticks.length < 2) {
            if (m === 1) { m = 5; power /= 10; } else m = m === 10 ? 5 : m === 5 ? 2 : 1;
            ticks = multiples(lo, hi, m * power);
        }
        return ticks;
    }
    const near = (a, b) => a.length === b.length && a.every((v, i) => Math.abs(v - b[i]) <= 1e-9 * Math.max(1, Math.abs(b[i])));
    // Each labelled axis: its scale, its tick values in order (a redraw keeps
    // the label items it had and adds new ones after them) and how many
    // labels Vega hid.
    function axes(view) {
        const out = [];
        (function walk(node, scale) {
            if (node.marktype !== undefined) {
                if (node.role === 'axis-label') {
                    out.push({scale, values: node.items.map(t => t.datum.value).sort((p, q) => p - q),
                        hidden: node.items.filter(t => t.opacity === 0).length});
                    return;
                }
                (node.items || []).forEach(it => walk(it, node.role === 'axis' && it.datum ? it.datum.scale : scale));
                return;
            }
            (node.items || []).forEach(m => walk(m, scale));
        })(view.scenegraph().root, null);
        return out;
    }
    const labelled = (view, name) => axes(view).filter(a => a.scale === name).map(a => a.values);
    // The rule on every labelled axis of a linear scale the view holds.
    function rule(view, tag) {
        let ruled = 0;
        axes(view).forEach(a => {
            let s = null;
            try { s = view.scale(a.scale); } catch (e) { /* a facet cell's own scale */ }
            if (!s || s.type !== 'linear') return;
            const across = /(^|_)x$/.test(a.scale), d = s.domain(), r = s.range();
            const length = Math.abs(r[r.length - 1] - r[0]);
            const count = across ? Math.max(3, Math.floor(length / 90)) : Math.max(2, Math.round(length / 42));
            const want = niceTicks(Math.min(d[0], d[d.length - 1]), Math.max(d[0], d[d.length - 1]), count);
            check(near(a.values, want), tag + ' ' + a.scale + ': ticks ' + a.values + ' on ' + length + ' px of [' + d + '], the pictures draw ' + want);
            check(a.hidden === 0, tag + ' ' + a.scale + ': ' + a.hidden + ' labels hidden as overlapping');
            ruled++;
        });
        check(ruled >= 2, tag + ': ' + ruled + ' axes checked against the rule');
    }
    // The compiled axes of a scale: whether they compute the rule's count.
    // An axis that draws only its line (the x axis line at y = 0,
    // `_zeroLinePatch`) has no ticks to count.
    const compiled = (id, name) => {
        const out = [];
        (function walk(g) {
            (g.axes || []).forEach(a => { if (a.scale === name && !(a.labels === false && a.ticks === false && a.grid === false)) out.push(a.tickCount); });
            (g.marks || []).forEach(m => { if (m.type === 'group') walk(m); });
        })((AoV._results[id] || {}).vgSpec || {});
        return out;
    };
    const ruledCount = t => !!(t && typeof t.signal === 'string' && t.signal.indexOf('isFinite(') === 0);

    // A step that throws is a failure; the results are written either way.
    try {
        const ids = ['tr-density', 'tr-prior', 'tr-basis', 'tr-trend', 'tr-small', 'tr-mid', 'tr-large',
            'tr-swap', 'tr-fit', 'tr-authored', 'tr-time', 'tr-bars'];
        for (const id of ids) await ready(id);

        // The reported charts: the pictures' ticks at the pictures' sizes.
        Object.keys(window.AOV_TICK_CASES).forEach(id => {
            const view = AoV.views[id], want = window.AOV_TICK_CASES[id];
            check(!!view, id + ': not drawn');
            if (!view) return;
            ['x', 'y'].forEach(ch => {
                const got = labelled(view, ch);
                check(got.length === 1 && near(got[0], want[ch]), id + ' ' + ch + ': ticks ' + JSON.stringify(got) + ', the picture draws ' + want[ch]);
                check(compiled(id, ch).length > 0 && compiled(id, ch).every(ruledCount), id + ' ' + ch + ': an axis without the rule');
            });
            rule(view, id);
        });
        // Every size: short and narrow plots, and a large one.
        ['tr-small', 'tr-mid', 'tr-large', 'tr-swap', 'tr-fit'].forEach(id => { if (AoV.views[id]) rule(AoV.views[id], id); });
        const large = AoV.views['tr-large'];
        check(large && near(labelled(large, 'x')[0] || [], [0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100]),
            'tr-large x: ' + JSON.stringify(large && labelled(large, 'x')) + ', not a tick per 100 px of 1,000');

        // A new width in the view: its count follows the drawn length.
        const mid = AoV.views['tr-mid'];
        if (mid) {
            const before = labelled(mid, 'x')[0] || [];
            mid.width(300);
            await mid.runAsync();
            rule(mid, 'tr-mid at 300 px');
            check((labelled(mid, 'x')[0] || []).length < before.length, 'tr-mid: as many x ticks at 300 px as at 660');
        }

        // A container-sized plot redrawn wider.
        const fit = AoV.views['tr-fit'];
        if (fit) {
            const narrow = fit.width(), few = (labelled(fit, 'x')[0] || []).length;
            document.getElementById('wrap-tr-fit').style.width = '1150px';
            check(AoV._resizeReembed('tr-fit'), 'tr-fit: the resize was not handled');
            const wide = await ready('tr-fit', fit);
            check(wide && wide.width() > narrow + 500, 'tr-fit: ' + narrow + ' px, then ' + (wide && wide.width()) + ' px');
            if (wide) {
                rule(wide, 'tr-fit at 1150 px');
                check((labelled(wide, 'x')[0] || []).length > few, 'tr-fit: no more x ticks at 1150 px than at ' + narrow);
            }
        }

        // New rows in the same view (a same-id swap): the count follows the domain.
        const held = AoV.views['tr-swap'];
        if (held) {
            check(near(labelled(held, 'y')[0] || [], [0, 0.5, 1]), 'tr-swap y before: ' + JSON.stringify(labelled(held, 'y')));
            AoV.updateSpec('tr-swap', window.AOV_TICK_UPDATE, {actions: false});
            for (let i = 0; i < 200 && near(labelled(AoV.views['tr-swap'], 'y')[0] || [], [0, 0.5, 1]); i++) await pause(10);
            await pause(150);
            const now = AoV.views['tr-swap'];
            check(now === held, 'tr-swap: the rows were not swapped into the drawn view');
            check(near(labelled(now, 'y')[0] || [], [0, 100, 200]), 'tr-swap y after: ' + JSON.stringify(labelled(now, 'y')));
            rule(now, 'tr-swap after');
        }

        // What the rule leaves alone.
        const authored = compiled('tr-authored', 'x');
        check(authored.length > 0 && authored.every(t => t === 12), 'tr-authored x: compiled counts ' + JSON.stringify(authored));
        check(AoV.views['tr-authored'] && near(labelled(AoV.views['tr-authored'], 'x')[0] || [], [0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100]),
            'tr-authored x: ' + JSON.stringify(AoV.views['tr-authored'] && labelled(AoV.views['tr-authored'], 'x')));
        check(compiled('tr-authored', 'y').every(ruledCount), 'tr-authored y: without the rule');
        // A time axis keeps the count it had: 7 across, or one per 40 px where fewer fit.
        const time = compiled('tr-time', 'x');
        check(time.length > 0 && time.every(t => t && t.signal === 'min(7, ceil(abs(span(range("x"))) / 40))'),
            'tr-time x: compiled counts ' + JSON.stringify(time));
        check(compiled('tr-time', 'y').every(ruledCount), 'tr-time y: without the rule');
        check(compiled('tr-bars', 'x').every(t => t === undefined), 'tr-bars x: ' + JSON.stringify(compiled('tr-bars', 'x')));
        check(compiled('tr-bars', 'y').length > 0 && compiled('tr-bars', 'y').every(ruledCount), 'tr-bars y: without the rule');
    } catch (e) {
        failures.push('the driver threw: ' + ((e && e.stack) || e));
    }

    const pre = document.createElement('pre');
    pre.id = 'aov-tick-rule-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
