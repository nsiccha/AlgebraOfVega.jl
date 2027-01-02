// Single-value domain browser checks (`_singularDomainPatch`): a colour whose
// rows all hold one value takes AlgebraOfGraphics' nonsingular limits ([0, v],
// [0, 1] at 0), a position or a diverging colour at its mid is centred on the
// value, the labels carry the digits of their step, rows that `updateData`
// brings re-decide it, and a domain with more than one value is unchanged.
// Values that differ only by rounding count as one.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    async function ready(id) {
        for (let i = 0; i < 500; i++) {
            const view = AoV.views[id];
            if (view && !AoV._inFlight[id]) {
                await pause();
                if (AoV.views[id] && !AoV._inFlight[id]) return AoV.views[id];
            }
            await pause();
        }
        throw new Error(id + ': embed did not complete');
    }
    async function update(id, rows, name) {
        AoV.updateData(id, rows, name);
        await pause(); await ready(id); await pause();
        return ready(id);
    }
    // Fill of each drawn region, by zone.
    function fills(view) {
        const out = {};
        (function walk(item) {
            if (item.mark?.marktype === 'shape' && item.datum && item.datum.zone !== undefined)
                out[item.datum.zone] = item.fill;
            (item.items || []).forEach(walk);
        })(view.scenegraph().root);
        return out;
    }
    // The texts of the axis and legend labels as drawn.
    function labels(view, role) {
        const out = [];
        (function walk(item) {
            if (item.mark?.marktype === 'text' && item.mark.role === role && item.text !== undefined) out.push(String(item.text));
            (item.items || []).forEach(walk);
        })(view.scenegraph().root);
        return out;
    }
    const sixDigits = labels => labels.filter(t => /\d\.\d{6}$/.test(t));
    const domain = (view, name) => JSON.stringify(view.scale(name).domain());
    const same = (o, keys, colour) => keys.every(k => o[k] === colour);

    try {
        // The reference: the two ends of yelloworangered over [0, 5].
        const multi = await ready('multi-map');
        check(domain(multi, 'color') === '[0,5]', 'multi-map: a two-value domain is unchanged, got ' + domain(multi, 'color'));
        const ref = fills(multi), low = ref.z1, high = ref.z3;
        check(!!low && !!high && low !== high, 'multi-map: 0 and 5 take two colours, got ' + JSON.stringify(ref));
        check(ref.z2 === low && ref.z4 === high, 'multi-map: equal values take equal colours, got ' + JSON.stringify(ref));

        // The named table, filled by name: every zone had 0 cases.
        await ready('single-map');
        const zeros = ['z1', 'z2', 'z3', 'z4'].map(zone => ({zone, cases: 0}));
        let map = await update('single-map', zeros, 'fill');
        let f = fills(map);
        check(Object.keys(f).length === 4, 'all 0: expected 4 regions, got ' + JSON.stringify(f));
        check(same(f, ['z1', 'z2', 'z3', 'z4'], low), 'all 0: every region takes the colour of 0 (' + low + '), got ' + JSON.stringify(f));
        check(domain(map, 'color') === '[0,1]', 'all 0: the colour domain is [0, 1], got ' + domain(map, 'color'));
        let legend = labels(map, 'legend-label');
        check(legend.length >= 2, 'all 0: the legend labels the scale, got ' + JSON.stringify(legend));
        check(legend.includes('0') || legend.includes('0.0'), 'all 0: the legend labels 0, got ' + JSON.stringify(legend));
        check(!sixDigits(legend).length, 'all 0: no six-decimal legend label, got ' + JSON.stringify(legend));

        // Rows with two values: the scale is the data's own again.
        map = await update('single-map', [{zone: 'z1', cases: 0}, {zone: 'z2', cases: 0}, {zone: 'z3', cases: 5}, {zone: 'z4', cases: 5}], 'fill');
        f = fills(map);
        check(domain(map, 'color') === '[0,5]', '0 and 5: the domain is the data\'s, got ' + domain(map, 'color'));
        check(same(f, ['z1', 'z2'], low) && same(f, ['z3', 'z4'], high), '0 and 5: the colours of multi-map, got ' + JSON.stringify(f));

        // All 5: [0, 5], as AlgebraOfGraphics' colorbar.
        map = await update('single-map', ['z1', 'z2', 'z3', 'z4'].map(zone => ({zone, cases: 5})), 'fill');
        f = fills(map);
        check(domain(map, 'color') === '[0,5]', 'all 5: the colour domain is [0, 5], got ' + domain(map, 'color'));
        check(same(f, ['z1', 'z2', 'z3', 'z4'], high), 'all 5: every region takes the colour of 5 over [0, 5] (' + high + '), got ' + JSON.stringify(f));
        legend = labels(map, 'legend-label');
        check(!sixDigits(legend).length && legend.length >= 2, 'all 5: legend labels, got ' + JSON.stringify(legend));

        // And back to all 0.
        map = await update('single-map', zeros, 'fill');
        f = fills(map);
        check(same(f, ['z1', 'z2', 'z3', 'z4'], low), 'all 0 again: the colour of 0, got ' + JSON.stringify(f));
        check(domain(map, 'color') === '[0,1]', 'all 0 again: [0, 1], got ' + domain(map, 'color'));

        // A diverging scale whose rows all hold its mid: the neutral colour,
        // centred as a position is.
        const midRef = fills(await ready('mid-ref'));
        const mid = await ready('single-mid');
        f = fills(mid);
        check(!!midRef.z2 && same(f, ['z1', 'z2', 'z3', 'z4'], midRef.z2), 'single-mid: every region takes the mid colour (' + midRef.z2 + '), got ' + JSON.stringify(f));
        check(domain(mid, 'color') === '[0,1,2]', 'single-mid: the domain is centred on the mid, got ' + domain(mid, 'color'));
        legend = labels(mid, 'legend-label');
        check(!sixDigits(legend).length && legend.length >= 2, 'single-mid: legend labels, got ' + JSON.stringify(legend));

        // The Rt figure with no bands: its rule at 1 is centred, and the
        // axis labels its ticks at their step.
        const ribbon = await ready('single-ribbon');
        check(domain(ribbon, 'y') === '[0,2]', 'single-ribbon: the y domain is [0, 2], got ' + domain(ribbon, 'y'));
        const axis = labels(ribbon, 'axis-label');
        check(axis.includes('1.0') || axis.includes('1'), 'single-ribbon: the axis labels 1, got ' + JSON.stringify(axis));
        check(axis.length >= 3, 'single-ribbon: the axis has ticks around 1, got ' + JSON.stringify(axis));
        check(!sixDigits(axis).length, 'single-ribbon: no six-decimal axis label, got ' + JSON.stringify(axis));

        // One point, at x 3 and y 0, under AoV's pan/zoom: both axes widen,
        // and the zoom's raw domain stays on the scales.
        const point = await ready('single-point');
        check(domain(point, 'x') === '[0,6]', 'single-point: x is centred on 3, got ' + domain(point, 'x'));
        check(domain(point, 'y') === '[-1,1]', 'single-point: y is centred on 0, got ' + domain(point, 'y'));
        check(!sixDigits(labels(point, 'axis-label')).length, 'single-point: no six-decimal axis label, got ' + JSON.stringify(labels(point, 'axis-label')));
        const vg = AoV._results['single-point'] && AoV._results['single-point'].vgSpec;
        const y = vg && (vg.scales || []).find(s => s.name === 'y');
        check(!!y && !!y.domainMin && !!y.domainMax, 'single-point: the y scale carries the widening, got ' + JSON.stringify(y));
        check(!!y && !!y.domainRaw, 'single-point: the y scale keeps its pan/zoom raw domain, got ' + JSON.stringify(y));
        check(!!vg && (vg.scales || []).some(s => s.name === 'y_aov_natural'), 'single-point: the natural y scale is defined');

        // A change of -100% computed in two ways: the axis of equal values;
        // and rows with a real span bring their own range back.
        let line = await ready('noisy-line');
        const change = JSON.stringify(labels(line, 'axis-label').filter(t => t.includes('00') || t.includes('50')));
        check(change === '["−200","−150","−100","−50"]', 'noisy-line: the y labels of -100, got ' + change);
        check(labels(line, 'axis-label').every(t => t.length < 6), 'noisy-line: no label in steps of 1e-14, got ' + JSON.stringify(labels(line, 'axis-label')));
        line = await update('noisy-line', [{x: 1, y: -100}, {x: 2, y: -50}], 'change');
        check(domain(line, 'y') === '[-102.5,-47.5]', 'noisy-line: a real span keeps its range and air, got ' + domain(line, 'y'));
    } catch (e) {
        failures.push(String(e && e.stack || e));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-singular-domain-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
