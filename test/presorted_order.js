// `presorted` (snag `aov-presorted-no-a2a88307`): Vega draws a categorical
// scale in the order the rows bring its values, also for rows a page sends
// later by name (`AoV.updateData(id, rows, name)`) and for a coloured ribbon
// that grows a group (`_withRibbonGroups`). A ribbon without `presorted`
// still orders its groups as Vega-Lite sorts them.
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

    try {
        let d = await domain('po-scatter', 'y', 3);
        check(d === 'mu|log_tau|theta[1]', 'po-scatter: y drawn as ' + d);

        // Typed-empty, then filled by name: the order of the rows sent.
        await ready('po-named');
        AoV.updateData('po-named', F.named, 'summary');
        d = await domain('po-named', 'y', 3);
        check(d === 'theta[1]|mu|log_tau', 'po-named: y drawn as ' + d + ' after updateData');

        d = await domain('po-bands', 'y', 3);
        check(d === 'mu|log_tau|theta[1]', 'po-bands: y drawn as ' + d);
        // New rows with other categories: drawn in the order they arrive. (A
        // category the plot already draws keeps its place in one replacing
        // pulse, as Vega's dataflow keeps it.)
        AoV.updateData('po-bands', F.bands);
        for (let i = 0; i < 200 && AoV.views['po-bands'].scale('y').domain()[0] !== 'sigma'; i++) await pause();
        d = AoV.views['po-bands'].scale('y').domain().join('|');
        check(d === 'sigma|beta|alpha', 'po-bands: y drawn as ' + d + ' after another model\'s rows');

        // A presorted ribbon colour: groups in the rows' order, a new group last.
        d = await domain('po-ribbon', 'color', 3);
        check(d === 'zeta|alpha|mid', 'po-ribbon: colours drawn as ' + d);
        let view = AoV.views['po-ribbon'];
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
