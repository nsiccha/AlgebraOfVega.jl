// A figure whose scale fixes its domain as two numbers that follow the rows,
// swapped in under the same plot id with other rows and another domain,
// keeps its view and the reader's zoom and spans the new domain. See
// test/fixed_domain_swap.jl.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
    const uncaught = [];
    window.addEventListener('error', e => uncaught.push(String(e.message)));
    const logged = [];
    const consoleError = console.error;
    console.error = function () { logged.push(Array.prototype.map.call(arguments, String).join(' ')); return consoleError.apply(console, arguments); };
    async function until(ready, what) {
        for (let i = 0; i < 400; i++) {
            if (ready()) return true;
            await pause(25);
        }
        failures.push(what + ': timed out');
        return false;
    }
    const FIX = window.AOV_FIXTURES, DOMAINS = window.AOV_DOMAINS;
    const swap = (target, html) => htmx.swap(target, html, {swapStyle: 'innerHTML', settleDelay: 20},
        {contextElement: target});
    const answer = (fixture, note) => '<div class="answer"><p class="note">' + note + '</p>' + fixture + '</div>';
    const shown = id => document.getElementById(id);
    const view = id => AoV.views[id];
    const ownView = id => !!view(id) && !!shown(id) && shown(id).contains(view(id).container());
    const close = (a, b) => Math.abs(a - b) <= 1e-9 * Math.max(Math.abs(a), Math.abs(b));

    // The concentration panel's y scale: the compiled spec's one log scale.
    function logScale(id) {
        const vg = AoV._results[id] && AoV._results[id].vgSpec;
        const s = vg && (vg.scales || []).filter(s => s.type === 'log');
        return s && s.length === 1 ? s[0] : null;
    }
    function domainOf(id) {
        const s = logScale(id);
        return s ? view(id).scale(s.name).domain().map(Number) : null;
    }
    // The label values of the left axis of the stack's first panel.
    function leftTicks(id) {
        const out = [];
        (function walk(item, inPanel) {
            if (!item) return;
            if (item.name === 'concat_0_group') inPanel = true;
            if (inPanel && item.role === 'axis-label') (item.items || []).forEach(l => out.push(+l.datum.value));
            if (inPanel && item.marktype === 'group' && item.role === 'axis') {
                (item.items || []).forEach(axis => { if (axis.orient === 'left') walk(axis, true); });
                return;
            }
            (item.items || []).forEach(it => walk(it, inPanel));
        })(view(id) && view(id).scenegraph().root, false);
        return out.sort((a, b) => a - b);
    }
    function spans(id, want, stage) {
        const got = domainOf(id);
        check(!!got, stage + ': the concentration panel is on one log scale');
        check(!!got && close(got[0], want[0]) && close(got[1], want[1]),
            stage + ': the log axis spans ' + JSON.stringify(want) + ' (got ' + JSON.stringify(got) + ')');
    }
    function cutIs(id, key, stage) {
        const want = DOMAINS[key];
        spans(id, want, stage);
        const ticks = leftTicks(id);
        check(ticks.length >= 2, stage + ': the log axis is labelled (' + JSON.stringify(ticks) + ')');
        check(ticks.every(t => t >= want[0] * (1 - 1e-9) && t <= want[1] * (1 + 1e-9)),
            stage + ': every label lies inside ' + JSON.stringify(want) + ' (got ' + JSON.stringify(ticks) + ')');
    }

    // The reader's zoom of the log panel's y, as a wheel zoom or a pan sets
    // it: the top-level field signal (`grid_p<k>_<field>`) of the panel's
    // own zoom selection, which its scale's domainRaw reads.
    function zoomSignal(id) {
        const s = logScale(id), raw = s && s.domainRaw && s.domainRaw.signal;
        const m = raw && /grid(?:_p\d+)?\["[^"]+"\]/.exec(raw);
        const refs = AoV._zoomFieldSignals((AoV._results[id].vgSpec || {}).signals);
        return m ? refs[m[0]] || null : null;
    }
    async function zoom(id, interval) {
        const name = zoomSignal(id);
        check(!!name, 'zoom: the log scale reads a zoom selection of its own (' +
            JSON.stringify(logScale(id) && logScale(id).domainRaw) + ')');
        if (!name) return;
        view(id).signal(name, interval);
        await view(id).runAsync();
    }

    async function settled(id, stage) {
        await until(() => ownView(id) && !AoV._inFlight[id] && !(AoV._adopting || {})[id], stage + ': the figure settles');
        await pause(600);   // a fit correction re-embeds once
        check(document.querySelectorAll('[id="' + id + '"]').length === 1, stage + ': one element has the id');
        check(ownView(id), stage + ': the plot has a view, drawn in the shown element');
        return {view: view(id), el: shown(id)};
    }
    async function kept(id, stage, before, note) {
        const now = await settled(id, stage);
        check(now.view === before.view, stage + ': the view is kept (no new embed)');
        check(now.el === before.el, stage + ': the plot element is kept');
        if (note) {
            const a = now.el && now.el.closest('.answer');
            check(!!a && a.querySelector('.note').textContent === note, stage + ': the plot sits in the new answer');
        }
        return now;
    }
    async function embedded(id, stage, before, note) {
        const now = await settled(id, stage);
        check(now.view !== before.view && now.el !== before.el, stage + ': a new embed in the new element');
        const a = now.el && now.el.closest('.answer');
        check(!!a && a.querySelector('.note').textContent === note, stage + ': the plot sits in the new answer');
        return now;
    }

    // --- Bruno's Time course: the concentration on a clamped log axis ---
    const ID = 'tc-plot', result = document.getElementById('result');
    swap(result, answer(FIX.a, '60 mg'));
    let state = await settled(ID, 'first render');
    cutIs(ID, 'a', 'first render');

    // Another dose: the highest value drawn, and with it the domain, moves.
    swap(result, answer(FIX.b, '65 mg'));
    state = await kept(ID, 'another dose', state, '65 mg');
    cutIs(ID, 'b', 'another dose');
    // The same figure again: rows and domain unchanged.
    swap(result, answer(FIX.b_again, '65 mg again'));
    state = await kept(ID, 'same domain', state, '65 mg again');
    cutIs(ID, 'b', 'same domain');

    // The reader zooms the log panel, then the dose changes: the zoom stays,
    // and clearing it shows the new domain. The zoom keeps the axis's widest
    // label (10,000): a zoom that narrows the labels makes the swap's
    // relayout widen this runtime-sized stack back by an embed, which drops
    // the zoom with any swap of rows, fixed domain or not (_fitCorrection,
    // AlgebraOfVega todo 0fpgozy).
    const zoomed = [1, 10000];
    await zoom(ID, zoomed);
    spans(ID, zoomed, 'zoomed');
    swap(result, answer(FIX.c, '80 mg'));
    state = await kept(ID, 'another dose while zoomed', state, '80 mg');
    spans(ID, zoomed, 'another dose while zoomed: the zoom stays;');
    await zoom(ID, null);
    cutIs(ID, 'c', 'zoom cleared');

    // update_spec with another dose, into the shown plot.
    swap(document.getElementById('sink'), FIX.update_d);
    await until(() => { const d = domainOf(ID); return !!d && close(d[1], DOMAINS.d[1]); }, 'update_spec: the new domain draws');
    state = await kept(ID, 'update_spec', state, null);
    cutIs(ID, 'd', 'update_spec');

    // A re-embed (as a resize or a theme switch does) draws the current
    // spec: the domain the last update brought stays.
    const old = view(ID);
    AoV._reembeds[ID]();
    await until(() => ownView(ID) && view(ID) !== old && !AoV._inFlight[ID], 're-embed: a new view');
    state = await settled(ID, 're-embed');
    cutIs(ID, 'd', 're-embed');

    // Controls: a changed axis title, and a log axis turned linear, are
    // structural and embed afresh.
    swap(result, answer(FIX.title, 'Other title'));
    state = await embedded(ID, 'changed title', state, 'Other title');
    cutIs(ID, 'd', 'changed title');
    swap(result, answer(FIX.linear, 'Linear'));
    state = await embedded(ID, 'linear axis', state, 'Linear');
    check(!logScale(ID), 'linear axis: no log scale is left');

    // --- Control: the same figure on linear axes is kept across doses ---
    const TYP = 'typ-plot', typical = document.getElementById('typical');
    swap(typical, answer(FIX.typ_a, 'Typical 60 mg'));
    let tstate = await settled(TYP, 'typical: first render');
    swap(typical, answer(FIX.typ_b, 'Typical 65 mg'));
    tstate = await kept(TYP, 'typical: another dose', tstate, 'Typical 65 mg');

    // --- An authored x domain the Intervals drawing widens by its dodge ---
    const DOSE = 'dose-plot', doses = document.getElementById('doses');
    swap(doses, answer(FIX.ladder_a, 'Ladder a'));
    let dstate = await settled(DOSE, 'ladder: first render');
    if (AoV._ribbonViews[DOSE] && AoV._ribbonViews[DOSE].view !== 'intervals') {
        const iv = Array.from(shown(DOSE).closest('figure').querySelectorAll('[data-aov-ribbon-view-for="' + DOSE + '"]'))
            .find(b => b.dataset.view === 'intervals');
        check(!!iv, 'ladder: the switch offers the Intervals drawing');
        const was = view(DOSE);
        if (iv) iv.click();
        await until(() => ownView(DOSE) && view(DOSE) !== was && !AoV._inFlight[DOSE], 'ladder: the Intervals drawing draws');
        dstate = await settled(DOSE, 'ladder: intervals');
    }
    check(AoV._ribbonViews[DOSE] && AoV._ribbonViews[DOSE].view === 'intervals', 'ladder: the Intervals drawing is shown');
    const xOf = (v, vg) => {
        const s = (vg.scales || []).filter(s => s.type === 'log');
        return s.length === 1 ? v.scale(s[0].name).domain().map(Number) : null;
    };
    const before = xOf(view(DOSE), AoV._results[DOSE].vgSpec);
    swap(doses, answer(FIX.ladder_b, 'Ladder b'));
    dstate = await kept(DOSE, 'ladder: another ladder', dstate, 'Ladder b');
    check(AoV._ribbonViews[DOSE].view === 'intervals', 'ladder: the Intervals drawing is kept');
    const got = xOf(view(DOSE), AoV._results[DOSE].vgSpec);
    check(!!before && !!got && (!close(before[0], got[0]) || !close(before[1], got[1])),
        'ladder: the new dodge step widens the x domain differently (' + JSON.stringify(before) + ' → ' + JSON.stringify(got) + ')');
    // What an embed of the new ladder spans, at the same width (the scale's
    // padding widens the domain by pixels): the runtime's own re-embed.
    const kept_ = view(DOSE);
    AoV._reembeds[DOSE]();
    await until(() => ownView(DOSE) && view(DOSE) !== kept_ && !AoV._inFlight[DOSE], 'ladder: a re-embed draws');
    await settled(DOSE, 'ladder: re-embed');
    const want = xOf(view(DOSE), AoV._results[DOSE].vgSpec);
    check(!!got && !!want && close(got[0], want[0]) && close(got[1], want[1]),
        'ladder: the x axis spans what an embed spans (' + JSON.stringify(got) + ' vs ' + JSON.stringify(want) + ')');

    check(uncaught.length === 0, 'uncaught errors: ' + uncaught.join(' | '));
    check(logged.length === 0, 'console errors: ' + logged.join(' | '));
    return {checks, failures};
})().catch(e => ({checks: 0, failures: [String(e && e.stack || e)]})).then(report => {
    document.getElementById('aov-fixed-domain-results').textContent = JSON.stringify(report);
});
