// `presorted` (snag `aov-presorted-no-a2a88307`): Vega draws a categorical
// scale in the order the rows bring its values, also for rows a page sends
// later by name (`AoV.updateData(id, rows, name)`), for rows and specs that
// only reorder the categories it draws (`_replacement`, `_swapData`), and for
// a coloured ribbon that grows a group (`_withRibbonGroups`). A ribbon without
// `presorted` still orders its groups as Vega-Lite sorts them.
(async function () {
    const F = window.AOV_FIXTURE;
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    async function ready(id, previous) {
        for (let i = 0; i < 300; i++) {
            const view = AoV.views[id];
            if (view && view !== previous && !AoV._inFlight[id]) return view;
            await pause();
        }
        throw new Error(id + ': embed did not complete');
    }
    // The drawn domain of `scale` once it has `n` values.
    async function domain(id, scale, n, previous) {
        let view = await ready(id, previous), d = [];
        for (let i = 0; i < 200; i++) {
            view = AoV.views[id];
            d = view.scale(scale).domain();
            if (d.length === n) break;
            await pause();
        }
        return d.join('|');
    }
    // The colour group of each first-kind (outer band) ribbon layer.
    const groupLayers = id => {
        const spec = AoV._cur[id].spec, host = spec.spec && spec.spec.layer ? spec.spec : spec;
        return host.layer.filter(l => l._lr_group !== undefined && l.mark &&
            (l.mark.type || l.mark) === 'area').map(l => l._lr_group).join('|');
    };

    // The drawn domain of `scale` once its first value is `first`.
    async function domainFrom(id, scale, first) {
        for (let i = 0; i < 200 && AoV.views[id].scale(scale).domain()[0] !== first; i++) await pause();
        return AoV.views[id].scale(scale).domain().join('|');
    }

    try {
        let d = await domain('po-scatter', 'y', 3);
        check(d === 'mu|log_tau|theta[1]', 'po-scatter: y drawn as ' + d);
        // A refreshed spec whose rows reverse the same parameters, swapped
        // into the live view: drawn in the new order.
        let view = AoV.views['po-scatter'];
        AoV.updateSpec('po-scatter', F.scatter_reversed);
        d = await domainFrom('po-scatter', 'y', 'theta[1]');
        check(d === 'theta[1]|log_tau|mu', 'po-scatter: y drawn as ' + d + ' after update_spec reversed the rows');
        check(AoV.views['po-scatter'] === view, 'po-scatter: update_spec re-embedded instead of swapping the rows in');

        // Typed-empty, then filled by name: the order of the rows sent.
        await ready('po-named');
        AoV.updateData('po-named', F.named, 'summary');
        d = await domain('po-named', 'y', 3);
        check(d === 'theta[1]|mu|log_tau', 'po-named: y drawn as ' + d + ' after updateData');

        d = await domain('po-bands', 'y', 3);
        check(d === 'mu|log_tau|theta[1]', 'po-bands: y drawn as ' + d);
        // The same parameters re-sent in another order. Vega keeps the place
        // of a category that survives one pulse, so the runtime empties the
        // dataset in a pulse of its own first (`_replacement`).
        AoV.updateData('po-bands', F.bands_reversed);
        d = await domainFrom('po-bands', 'y', 'theta[1]');
        check(d === 'theta[1]|log_tau|mu', 'po-bands: y drawn as ' + d + ' after the rows were sent reversed');
        // Another model's parameters: drawn in the order they arrive.
        AoV.updateData('po-bands', F.bands);
        d = await domainFrom('po-bands', 'y', 'sigma');
        check(d === 'sigma|beta|alpha', 'po-bands: y drawn as ' + d + ' after another model\'s rows');
        // Only a plot with a scale in its rows' order takes the extra pulse.
        check(AoV._keepsRowOrder(AoV._cur['po-bands'].spec) && !AoV._keepsRowOrder(AoV._cur['po-ribbon-plain'].spec),
            'po-bands / po-ribbon-plain: _keepsRowOrder reads ' + AoV._keepsRowOrder(AoV._cur['po-bands'].spec) +
            ' / ' + AoV._keepsRowOrder(AoV._cur['po-ribbon-plain'].spec));

        // A presorted ribbon colour: groups in the rows' order, a new group last.
        d = await domain('po-ribbon', 'color', 3);
        check(d === 'zeta|alpha|mid', 'po-ribbon: colours drawn as ' + d);
        view = AoV.views['po-ribbon'];
        AoV.appendData('po-ribbon', F.beta);
        d = await domain('po-ribbon', 'color', 4, view);
        check(d === 'zeta|alpha|mid|beta', 'po-ribbon: colours drawn as ' + d + ' after a new group');
        check(groupLayers('po-ribbon') === 'zeta|alpha|mid|beta',
            'po-ribbon: band layers for ' + groupLayers('po-ribbon'));

        // Control: without presorted the groups stay sorted.
        d = await domain('po-ribbon-plain', 'color', 3);
        check(d === 'alpha|mid|zeta', 'po-ribbon-plain: colours drawn as ' + d);
        view = AoV.views['po-ribbon-plain'];
        AoV.appendData('po-ribbon-plain', F.beta);
        d = await domain('po-ribbon-plain', 'color', 4, view);
        check(d === 'alpha|beta|mid|zeta', 'po-ribbon-plain: colours drawn as ' + d + ' after a new group');
    } catch (e) {
        failures.push(String(e && e.stack || e));
    }
    const out = document.createElement('pre');
    out.id = 'aov-presorted-results';
    out.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(out);
})();
