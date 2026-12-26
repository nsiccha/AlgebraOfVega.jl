// Per-row Y scale browser checks (snag `per-panel-y-scal-81725851`): Bruno
// web-sim's Exposure by dose, a row per quantity, draws Cmax and AUC₂₄ on log
// y axes and Ctrough on a linear one, as one figure: its panels line up and fit
// the container, the x axis is labelled once, both drawings of the Ribbons |
// Intervals switch keep each panel's scale, the readout lists every panel's
// series under its title, a tooltip names its panel, a rule without the row
// field reaches every panel, and the channel picker remaps colour in every
// panel. No console error or warning is logged.
checkPanels(async ({samples, check, sleep, ready, items, axisTitles, surface,
    pointerAt, leave, box, yTypes, same, checkAxes, checkMedians}) => {
    const PANELS = window.AOV_PANELS, LOG = window.AOV_LOG;
    const expected = PANELS.map(p => LOG.includes(p) ? 'log' : 'linear');

    // Both embeds of the exposure figure: captioned, and a bare `vdraw`.
    for (const id of ['pr-caption', 'pr-bare']) {
        const view = await ready(id);
        const titles = checkAxes(id, view, expected);
        check(titles.filter(t => t === 'Dose (mg)').length === 1, id + ': x title drawn ' +
            titles.filter(t => t === 'Dose (mg)').length + ' times');
        const el = document.getElementById(id), drawing = surface(id);
        samples[id + ' widths'] = [drawing.clientWidth, el.clientWidth];
        check(drawing.clientWidth <= el.clientWidth + 1 && drawing.clientWidth > 0.8 * el.clientWidth,
            id + ': drawing ' + drawing.clientWidth + ' px in a ' + el.clientWidth + ' px container');
        // Every panel's plot area starts at the same x and is as wide.
        const groups = items(view, it => it.mark.marktype === 'group' && /^concat_\d+_group$/.test(it.mark.name || ''));
        const xs = groups.map(g => Math.round(g.item.x)), ws = groups.map(g => Math.round(g.item.width));
        check(groups.length === PANELS.length && new Set(xs).size === 1 && new Set(ws).size === 1,
            id + ': panels not aligned ' + JSON.stringify([xs, ws]));
    }

    const id = 'pr-caption';
    let view = await ready(id);
    check(!!document.querySelector('[data-aov-ribbon-view-for="' + id + '"]'), 'no Ribbons | Intervals switch');
    check(Object.keys(view.getState().signals).some(k => k.startsWith('legend_selection')), 'no legend selection');

    // The readout at 40 mg lists every panel's series under its title.
    const median = items(view, it => it.mark.role === 'mark' && it.mark.marktype === 'line' &&
        it.datum && it.datum.panel === PANELS[0] && +it.datum.dose === 40)[0];
    check(!!median, 'no median line point at 40 mg in ' + PANELS[0]);
    if (median) {
        pointerAt(id, median);
        await sleep(40);
        const lines = box(id);
        samples.readout = lines;
        check(!!lines && same(lines.filter(l => PANELS.includes(l)), PANELS), 'readout headings ' + JSON.stringify(lines));
        check(!!lines && lines.filter(l => /^(5th|50th|95th): /.test(l)).length === 9, 'readout series ' + JSON.stringify(lines));
        check(!!lines && !lines.includes('Exposure'), 'readout names the mapping title ' + JSON.stringify(lines));
        leave(id);
        await sleep(30);
    }

    // The interval drawing keeps each panel's scale type and title, and a
    // median point's tooltip names its panel.
    AoV.setRibbonView(id, 'intervals');
    view = await ready(id, view);
    const itypes = yTypes(view);
    samples['intervals y types'] = itypes;
    check(same(itypes, expected), 'intervals drawing: y types ' + JSON.stringify(itypes));
    const ititles = axisTitles(view);
    check(PANELS.every(p => ititles.includes(p)), 'intervals drawing: axis titles ' + JSON.stringify(ititles));
    await checkMedians(id, view);
    AoV.setRibbonView(id, 'ribbons');
    view = await ready(id, view);
    check(same(yTypes(view), expected), 'back to ribbons: y types ' + JSON.stringify(yTypes(view)));

    // A rule whose rows lack the row field reaches every panel.
    view = await ready('pr-rule');
    const rules = items(view, it => it.mark.role === 'mark' && it.mark.marktype === 'rule' && it.datum && +it.datum.dose === 20);
    check(rules.length === PANELS.length, 'pr-rule: ' + rules.length + ' rules, expected one per panel');
    check(same(yTypes(view), expected), 'pr-rule: y types ' + JSON.stringify(yTypes(view)));

    // The picker remaps colour in every panel and keeps each panel's
    // scale and title; the row it is keyed by stays.
    const pk = 'pr-picker';
    view = await ready(pk);
    const fills = v => [...new Set(items(v, it => it.mark.role === 'mark' && it.mark.marktype === 'symbol' &&
        it.datum && it.datum.panel !== undefined).map(i => i.item.fill))];
    check(fills(view).length === 3, pk + ': starts with 3 percentile colours ' + JSON.stringify(fills(view)));
    AoV.remapEncoding(pk, {color: ''});
    view = await ready(pk, view);
    check(fills(view).length === 1, pk + ': colour cleared, fills ' + JSON.stringify(fills(view)));
    check(same(yTypes(view), expected), pk + ': colour cleared, y types ' + JSON.stringify(yTypes(view)));
    let ptitles = axisTitles(view);
    check(PANELS.every(p => ptitles.includes(p)), pk + ': colour cleared, axis titles ' + JSON.stringify(ptitles));
    AoV.remapEncoding(pk, {color: 'percentile'});
    view = await ready(pk, view);
    check(fills(view).length === 3, pk + ': colour restored, fills ' + JSON.stringify(fills(view)));
    check(same(yTypes(view), expected), pk + ': colour restored, y types ' + JSON.stringify(yTypes(view)));
    check(!!AoV._panelLabelsOf(AoV._cur[pk].spec), pk + ': the remap dropped the panel titles record');
    check(same(yTypes(view), expected), pk + ': y types ' + JSON.stringify(yTypes(view)));
});
