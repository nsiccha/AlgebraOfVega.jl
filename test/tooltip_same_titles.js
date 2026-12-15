// Tooltip rows that share a title (snag `tooltip-rows-wit-3d907aff`): hovering
// a mark shows every row the spec names, each under its title as written,
// read from the page the way the reporter read it (`#vg-tooltip-element`).
// The rows: a step bar (status and percentage both `Progress (%)`), an
// automatic tooltip of three coinciding mapping labels, a hand-written spec
// (told apart by the runtime, not the lowering), and a picker remap that
// writes a second `Dose (mg)` row. The repeated title's WORD JOINER draws as
// nothing: both `Progress (%)` keys are equally wide. The runtime's copy of
// the rule gives the rows Julia's `_distinct_tooltip_titles` gives
// (`window.AOV_LOCKSTEP`), the readout reads titles without the marks, and a
// per-panel rename keeps every row. On the bare `to_html` page (`AOV_BARE`)
// only the step bar is drawn, by vega-embed alone.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
    const MARK = '\u2060';
    const plain = s => String(s).replace(/\u2060[\u2060\u200c]*$/, '');
    const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

    async function ready(id, prev) {
        for (let i = 0; i < 500; i++) {
            const view = AoV.views[id];
            if (view && view !== prev && !AoV._inFlight[id]) return view;
            await sleep(10);
        }
        throw new Error(id + ': embed did not complete');
    }
    async function bareView() {
        for (let i = 0; i < 500; i++) {
            if (window.__aovBare && window.__aovBare.length) return window.__aovBare[0].view;
            await sleep(10);
        }
        throw new Error('bare: vegaEmbed did not resolve');
    }
    // Scenegraph items matching `pred`, with their centre in view coordinates.
    function items(view, pred) {
        const out = [];
        (function walk(item, dx, dy) {
            if (item.mark && pred(item)) {
                const b = item.bounds;
                out.push({item, x: dx + (b.x1 + b.x2) / 2, y: dy + (b.y1 + b.y2) / 2});
            }
            const gx = item.mark && item.mark.marktype === 'group' ? dx + (item.x || 0) : dx;
            const gy = item.mark && item.mark.marktype === 'group' ? dy + (item.y || 0) : dy;
            (item.items || []).forEach(child => walk(child, gx, gy));
        })(view.scenegraph().root, 0, 0);
        return out;
    }
    const surface = id => document.querySelector('#' + id + ' canvas, #' + id + ' svg');
    function moveTo(target, clientX, clientY) {
        const opts = {bubbles: true, cancelable: true, pointerId: 1, isPrimary: true, pointerType: 'mouse',
            clientX, clientY};
        target.dispatchEvent(new PointerEvent('pointermove', opts));
        target.dispatchEvent(new MouseEvent('mousemove', opts));
    }
    function hoverAt(id, view, at) {
        const rect = surface(id).getBoundingClientRect(), origin = view.origin(), pad = view.padding();
        moveTo(surface(id), rect.left + origin[0] + pad.left + at.x, rect.top + origin[1] + pad.top + at.y);
    }
    function leave(id) {
        surface(id).dispatchEvent(new PointerEvent('pointerout', {bubbles: true, pointerId: 1, isPrimary: true, pointerType: 'mouse'}));
        surface(id).dispatchEvent(new MouseEvent('mouseout', {bubbles: true}));
    }
    // The shown tooltip's key and value cells, once it shows `want` among its values.
    async function shown(want) {
        let last = null;
        for (let i = 0; i < 50; i++) {
            const el = document.getElementById('vg-tooltip-element');
            if (el && el.classList.contains('visible')) {
                const keys = [...el.querySelectorAll('td.key')], vals = [...el.querySelectorAll('td.value')];
                last = {keys, vals, keyText: keys.map(e => e.textContent), valText: vals.map(e => e.textContent)};
                if (last.valText.indexOf(want) !== -1) return last;
            }
            await sleep(10);
        }
        return last;
    }
    // A text's drawn width.
    function width(el) {
        const r = document.createRange();
        r.selectNodeContents(el);
        return r.getBoundingClientRect().width;
    }
    const bar = step => it => it.mark.marktype === 'rect' && it.mark.role === 'mark' && it.datum && it.datum.step === step;
    const point = it => it.mark.marktype === 'symbol' && it.mark.role === 'mark' && it.datum;

    // The step bar: the share keeps its row, under a title that reads `Progress (%)`.
    async function stepBar(id, view) {
        const found = items(view, bar('2'));
        check(found.length === 1, id + ': expected one bar for step 2, got ' + found.length);
        if (!found.length) return;
        const it = found[0].item, keys = Object.keys(it.tooltip || {});
        check(same(keys.map(plain), ['Step', 'Progress (%)', 'Progress (%)']), id + ': bar tooltip keyed ' + JSON.stringify(keys));
        check(keys[1] === 'Progress (%)' && keys[2] === 'Progress (%)' + MARK, id + ': the first row lost its title or the second has no mark: ' + JSON.stringify(keys));
        check(same(Object.values(it.tooltip || {}), ['2', 'in progress', '63%']), id + ': bar tooltip values ' + JSON.stringify(it.tooltip));
        // The mark's accessible description lists the share too.
        check(typeof it.description === 'string' && it.description.indexOf('63%') !== -1 && it.description.indexOf('in progress') !== -1,
            id + ': description ' + JSON.stringify(it.description));
        // The first bar's tooltip covers part of the second. Aim through its
        // last cell and stop there. Dispatching straight to the canvas would
        // bypass the browser hit test that used to give the move to the cell.
        surface(id).scrollIntoView({block: 'center'});
        hoverAt(id, view, items(view, bar('1'))[0]);
        const first = await shown('100%');
        if (!first || first.valText[2] !== '100%') throw new Error(id + ': first bar did not show 100%');
        const cell = first.vals[2].getBoundingClientRect();
        const x = cell.left + cell.width / 2, y = cell.top + cell.height / 2;
        const target = document.elementFromPoint(x, y);
        if (target !== surface(id)) throw new Error(id + ': move through the tooltip hit ' + target?.tagName);
        moveTo(target, x, y);
        const s = await shown('63%');
        check(s !== null, id + ': hovering the bar shows no tooltip');
        if (s) {
            check(same(s.keyText.map(plain), ['Step', 'Progress (%)', 'Progress (%)']), id + ': the hovered bar shows keys ' + JSON.stringify(s.keyText));
            check(same(s.valText, ['2', 'in progress', '63%']), id + ': the hovered bar shows values ' + JSON.stringify(s.valText));
            if (s.keys.length === 3) {
                const a = width(s.keys[1]), b = width(s.keys[2]);
                check(a > 0 && Math.abs(a - b) < 0.01, id + ': the two Progress (%) keys are drawn ' + a + ' and ' + b + ' px wide');
            }
        }
        leave(id);
        await sleep(30);
    }

    try {
        if (window.AOV_BARE) {
            await stepBar('bare', await bareView());
        } else {
            await stepBar('plan', await ready('plan'));

            // Three coinciding mapping labels: three rows, each `Value`.
            const auto = await ready('auto');
            const pts = items(auto, it => point(it) && it.datum.x === 1);
            check(pts.length === 1, 'auto: expected one point at x = 1, got ' + pts.length);
            if (pts.length) {
                const keys = Object.keys(pts[0].item.tooltip || {});
                check(same(keys, ['Value', 'Value' + MARK, 'Value' + MARK + MARK]), 'auto: point tooltip keyed ' + JSON.stringify(keys));
                hoverAt('auto', auto, pts[0]);
                const s = await shown('3');
                check(s !== null && same(s.keyText.map(plain), ['Value', 'Value', 'Value']) && same(s.valText, ['1', '2', '3']),
                    'auto: the hovered point shows ' + JSON.stringify(s && [s.keyText, s.valText]));
                leave('auto');
                await sleep(30);
            }

            // A hand-written spec: the runtime tells its rows apart.
            const hand = await ready('hand');
            const hp = items(hand, point);
            check(hp.length === 1, 'hand: expected one point, got ' + hp.length);
            if (hp.length) {
                check(same(Object.keys(hp[0].item.tooltip || {}), ['V', 'V' + MARK]), 'hand: tooltip keyed ' + JSON.stringify(Object.keys(hp[0].item.tooltip || {})));
                hoverAt('hand', hand, hp[0]);
                const s = await shown('2');
                check(s !== null && same(s.keyText.map(plain), ['V', 'V']) && same(s.valText, ['1', '2']),
                    'hand: the hovered point shows ' + JSON.stringify(s && [s.keyText, s.valText]));
                leave('hand');
                await sleep(30);
            }

            // A picker remap whose colour row takes x's title: both are shown.
            const before = await ready('pick');
            AoV.remapEncoding('pick', {color: 'h', _comboTitles: {g: 'Arm', h: 'Dose (mg)'}});
            const pick = await ready('pick', before);
            const pp = items(pick, it => point(it) && it.datum.x === 3);
            check(pp.length === 1, 'pick: expected one point at x = 3, got ' + pp.length);
            if (pp.length) {
                const keys = Object.keys(pp[0].item.tooltip || {});
                check(same(keys.map(plain).sort(), ['AUC', 'Dose (mg)', 'Dose (mg)']) && keys.indexOf('Dose (mg)' + MARK) !== -1,
                    'pick: remapped tooltip keyed ' + JSON.stringify(keys));
                hoverAt('pick', pick, pp[0]);
                const s = await shown('q');
                check(s !== null && s.valText.indexOf('3') !== -1 && s.valText.indexOf('9') !== -1 && s.valText.indexOf('q') !== -1,
                    'pick: the hovered point shows ' + JSON.stringify(s && [s.keyText, s.valText]));
                leave('pick');
            }

            // The runtime's rule is Julia's (LOCKSTEP `_distinct_tooltip_titles`).
            const L = window.AOV_LOCKSTEP;
            check(L && L.cases.length >= 9, 'lockstep: no cases');
            const canon = rows => JSON.stringify(rows.map(r => Object.keys(r).sort().map(k => [k, r[k]])));
            (L ? L.cases : []).forEach(function(rows, i) {
                const got = AoV._distinctTooltips({encoding: {tooltip: JSON.parse(JSON.stringify(rows))}}).encoding.tooltip;
                check(canon(got) === canon(L.expected[i]), 'lockstep case ' + i + ': runtime ' + canon(got) + ', Julia ' + canon(L.expected[i]));
            });
            // Nested units, and a spec with nothing repeated is left as it was.
            const nested = {layer: [{encoding: {tooltip: [{field: 'a', title: 'A'}, {field: 'b', title: 'A'}]}}],
                spec: {encoding: {tooltip: [{field: 'c', title: 'C'}, {field: 'd', title: 'C'}]}}};
            AoV._distinctTooltips(nested);
            check(nested.layer[0].encoding.tooltip[1].title === 'A' + MARK && nested.spec.encoding.tooltip[1].title === 'C' + MARK,
                'nested: ' + JSON.stringify(nested));

            // The readout reads a tooltip title without the marks.
            check(AoV._readoutTitleText('Value' + MARK + MARK) === 'Value', 'readout title: ' + JSON.stringify(AoV._readoutTitleText('Value' + MARK)));
            check(AoV._readoutTitleText('Value') === 'Value', 'readout title of a plain title changed');

            check(AoV._readoutTitleText('Value\u2060\u200c') === 'Value', 'readout kept part of a suffix');

            // A per-panel rename keeps every row, each under the panel's title.
            const value = {'Level (cm)': 1, ['Level (cm)' + MARK]: 2, 'Cmax (ng/mL)': 3, 'Level (cm): median (95% interval)': 4};
            const renamed = AoV._panelTooltipValue({y: {field: 'lab', titles: ['Level (cm)']}}, {datum: {lab: 'Cmax (ng/mL)'}}, value);
            const rk = Object.keys(renamed);
            check(rk.length === 4 && same(Object.values(renamed).sort(), [1, 2, 3, 4]), 'panel rename lost a row: ' + JSON.stringify(renamed));
            check(same(rk.map(plain).sort(), ['Cmax (ng/mL)', 'Cmax (ng/mL)', 'Cmax (ng/mL)', 'Cmax (ng/mL): median (95% interval)']),
                'panel rename keys ' + JSON.stringify(rk));
            check(renamed['Cmax (ng/mL)'] === 3 && renamed['Cmax (ng/mL): median (95% interval)'] === 4,
                'panel rename moved a row it did not rename: ' + JSON.stringify(renamed));
        }
    } catch (e) {
        failures.push(String(e && e.stack || e));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-tooltip-same-titles-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
