// A reader's zoom survives a same-id swap of a runtime-sized composition's
// rows, and clearing it lays the figure out again. See
// test/zoomed_stack_swap.jl.
window.AOV_EMBEDS = {};
(function () {
    const embed = window.vegaEmbed;
    window.vegaEmbed = function (el, spec, opts) {
        const k = typeof el === 'string' ? el.slice(1) : el && el.id;
        AOV_EMBEDS[k] = (AOV_EMBEDS[k] || 0) + 1;
        return embed.apply(this, arguments);
    };
})();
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
    const FIX = window.AOV_FIXTURES;
    const swap = (target, html) => htmx.swap(target, html, {swapStyle: 'innerHTML', settleDelay: 20},
        {contextElement: target});
    const answer = (fixture, note) => '<div class="answer"><p class="note">' + note + '</p>' + fixture + '</div>';
    const shown = id => document.getElementById(id);
    const view = id => AoV.views[id];
    const ownView = id => !!view(id) && !!shown(id) && shown(id).contains(view(id).container());
    const fit = id => (AoV._computedWidths || {})[id] || {};
    const drawing = id => shown(id).querySelector('canvas.marks, svg.marks');

    async function settled(id, stage) {
        await until(() => ownView(id) && !AoV._inFlight[id] && !(AoV._adopting || {})[id], stage + ': the figure settles');
        await pause(800);   // a fit correction lands, in place or by an embed
        check(ownView(id), stage + ': the plot has a view, drawn in the shown element');
        return {view: view(id), el: shown(id), embeds: AOV_EMBEDS[id], width: fit(id).width};
    }
    // The axis titles and labels drawn outside the drawing (scenegraph
    // bounds are relative to the enclosing group, which the origin offsets).
    function outside(id) {
        const v = view(id), w = drawing(id).clientWidth, origin = v.origin(), out = [];
        (function walk(item, x) {
            const mark = item.mark, group = mark && mark.marktype === 'group';
            if (mark && (mark.role === 'axis-label' || mark.role === 'axis-title')) (mark.items || []).forEach(t => {
                if (t.text === '' || t.opacity === 0) return;
                const x1 = origin[0] + x + t.bounds.x1, x2 = origin[0] + x + t.bounds.x2;
                if (x1 < -0.5 || x2 > w + 0.5) out.push(String(t.text) + ' at ' + x1.toFixed(1) + '–' + x2.toFixed(1));
            });
            (item.items || []).forEach(c => walk(c, group ? x + (item.x || 0) : x));
        })(v.scenegraph().root, 0);
        return out;
    }
    // The figure fits its column and draws every axis text inside. A stack
    // fills it exactly. A per-cell composition widens back by whole pixels
    // per cell, so it may fall short by less than the 2 px a widen-back
    // waits for (`over < -2`, _fitCorrection).
    function fits(id, stage) {
        const f = fit(id), w = drawing(id).clientWidth, slack = f.nCols > 1 ? 2 : 0;
        check(w <= f.budget && w >= f.budget - slack,
            stage + ': the drawing fills its column (' + w + ' px, budget ' + f.budget + ')');
        const out = outside(id);
        check(out.length === 0, stage + ': every axis text is inside the drawing (outside: ' + JSON.stringify(out) + ')');
    }
    async function kept(id, stage, before) {
        const now = await settled(id, stage);
        check(now.view === before.view, stage + ': the view is kept (no new embed)');
        check(now.el === before.el, stage + ': the plot element is kept');
        check(now.embeds === before.embeds, stage + ': no embed ran (' + before.embeds + ' → ' + now.embeds + ')');
        return now;
    }

    // A panel's own y zoom, as a wheel zoom over it sets it: the field
    // signal of its zoom selection (`grid_p<k>`, whose scale's domainRaw
    // reads it). A single plot's `grid` reads its store: every bound field
    // is set, x at its current domain.
    function panelZoom(id, k) {
        const refs = AoV._zoomFieldSignals((AoV._results[id].vgSpec || {}).signals);
        const keys = Object.keys(refs).filter(r => r.indexOf('grid_p' + k + '[') === 0);
        return keys.length === 1 ? refs[keys[0]] : null;
    }
    async function zoom(id, k, interval) {
        const v = view(id);
        if (k === null) {
            const x = v.scale('x').domain().slice();
            (v.signal('grid_tuple_fields') || []).forEach(f =>
                v.signal('grid_' + f.field, interval ? (f.channel === 'y' ? interval : x) : null));
        } else {
            const name = panelZoom(id, k);
            check(!!name, id + ': panel ' + k + ' has a y zoom selection of its own');
            if (!name) return;
            v.signal(name, interval);
        }
        await v.runAsync();
        await pause(300);   // a relayout on clearing it (_relayoutOnZoomClear)
    }
    const zoomOf = (id, k) => {
        const v = view(id);
        if (k === null) return v.scale('y').domain().map(Number);
        const name = panelZoom(id, k);
        return name ? v.signal(name) : null;
    };
    const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

    // --- Bruno's Time course: three stacked panels, runtime-sized ---
    const ID = 'tc-plot', result = shown('result') || document.getElementById('result');
    swap(result, answer(FIX.a, '60 mg'));
    let state = await settled(ID, 'stack: first render');
    check(fit(ID).kind === 'vconcat', 'stack: the runtime sizes it as a stack (' + fit(ID).kind + ')');
    // The first paint overshot its column and was corrected in place, with one embed.
    check(fit(ID).width < fit(ID).computed && state.embeds === 1,
        'stack: first render: corrected in place (' + fit(ID).computed + ' → ' + fit(ID).width + ' px, ' + state.embeds + ' embeds)');
    fits(ID, 'stack: first render');
    const unzoomedWidth = state.width;

    // The reader zooms the top panel's y to [0, 100]: its labels narrow
    // ("16,000" → "100"), so the next relayout needs less room.
    const narrow = [0, 100];
    await zoom(ID, 0, narrow);
    check(same(view(ID).scale('concat_0_y').domain().map(Number), narrow), 'stack: the top panel zooms to [0, 100]');
    // Another dose: the swap relays the stack out under the zoom, and the
    // width correction widens the panels back by what the zoom freed, in
    // place. Before, a stack had no width signal, so the correction
    // re-embedded twice and dropped the zoom (todo 0fpgozy).
    swap(result, answer(FIX.b, '65 mg'));
    state = await kept(ID, 'stack: another dose while zoomed', state);
    check(same(zoomOf(ID, 0), narrow), 'stack: another dose while zoomed: the zoom stays (' + JSON.stringify(zoomOf(ID, 0)) + ')');
    check(state.width > unzoomedWidth, 'stack: another dose while zoomed: the panels widened back (' +
        unzoomedWidth + ' → ' + state.width + ' px), which used to re-embed');
    fits(ID, 'stack: another dose while zoomed');
    // The same rows again, and update_spec with another dose.
    swap(result, answer(FIX.b_again, '65 mg again'));
    state = await kept(ID, 'stack: same rows while zoomed', state);
    check(same(zoomOf(ID, 0), narrow), 'stack: same rows while zoomed: the zoom stays');
    fits(ID, 'stack: same rows while zoomed');
    swap(document.getElementById('sink'), FIX.update_d);
    await pause(300);
    state = await kept(ID, 'stack: update_spec while zoomed', state);
    check(same(zoomOf(ID, 0), narrow), 'stack: update_spec while zoomed: the zoom stays');
    fits(ID, 'stack: update_spec while zoomed');

    // Clearing the zoom brings the full labels back: the stack is laid out
    // again and narrowed back to fit, in place.
    await zoom(ID, 0, null);
    state = await kept(ID, 'stack: zoom cleared', state);
    check(view(ID).scale('concat_0_y').domain()[1] > 1000, 'stack: zoom cleared: the top panel spans its rows again');
    check(state.width < fit(ID).computed, 'stack: zoom cleared: the panels are narrower than their column again (' + state.width + ' px)');
    fits(ID, 'stack: zoom cleared');

    // A zoom whose labels come out wider than the full ones: the swap's
    // relayout overshoots the column, and the stack narrows in place.
    const wide = [0.0001, 0.0002];
    const beforeWide = state.width;
    await zoom(ID, 0, wide);
    swap(result, answer(FIX.c, '80 mg'));
    state = await kept(ID, 'stack: another dose under a zoom with wider labels', state);
    check(same(zoomOf(ID, 0), wide), 'stack: another dose under a zoom with wider labels: the zoom stays');
    check(state.width < beforeWide, 'stack: another dose under a zoom with wider labels: the panels narrowed (' +
        beforeWide + ' → ' + state.width + ' px)');
    fits(ID, 'stack: another dose under a zoom with wider labels');
    await zoom(ID, 0, null);
    state = await kept(ID, 'stack: wide zoom cleared', state);
    fits(ID, 'stack: wide zoom cleared');

    // Unzoomed, rows that need less room still widen the stack back, now in
    // place too: a low dose's labels ("120") are narrower than "22,000".
    const beforeLow = state.width;
    swap(result, answer(FIX.low, '0.5 mg'));
    state = await kept(ID, 'stack: a low dose, unzoomed', state);
    check(state.width > beforeLow, 'stack: a low dose, unzoomed: the panels widened back (' + beforeLow + ' → ' + state.width + ' px)');
    fits(ID, 'stack: a low dose, unzoomed');

    // The "Show intervals" switch on the unzoomed stack: its relayout is
    // corrected in place too (todo 0vc06ig), so hiding is not a re-embed.
    check(AoV.setIntervals(ID, false) === true, 'stack: the stack offers the "Show intervals" switch');
    state = await kept(ID, 'stack: intervals hidden', state);
    fits(ID, 'stack: intervals hidden');
    AoV.setIntervals(ID, true);
    state = await kept(ID, 'stack: intervals shown', state);
    fits(ID, 'stack: intervals shown');

    // --- The same stack with its top panel on a log axis: the same rows ---
    const LOG = 'log-plot', logs = document.getElementById('logs');
    swap(logs, answer(FIX.log_b, 'log 65 mg'));
    let lstate = await settled(LOG, 'log stack: first render');
    await zoom(LOG, 0, [1, 100]);
    swap(logs, answer(FIX.log_b_again, 'log 65 mg again'));
    lstate = await kept(LOG, 'log stack: same rows while zoomed', lstate);
    check(same(zoomOf(LOG, 0), [1, 100]), 'log stack: same rows while zoomed: the zoom stays');
    fits(LOG, 'log stack: same rows while zoomed');

    // --- Per-panel Y keys: a column facet (hconcat) and a wrap (concat) ---
    for (const [PID, target, a, b, kind] of [['pc-plot', 'cols', 'pc', 'pc_b', 'hconcat'], ['pw-plot', 'wraps', 'pw', 'pw_b', 'concat']]) {
        const el = document.getElementById(target);
        swap(el, answer(FIX[a], kind));
        let pstate = await settled(PID, kind + ': first render');
        check(fit(PID).kind === kind, kind + ': the runtime sizes it as ' + kind + ' (' + fit(PID).kind + ')');
        const w0 = pstate.width;
        await zoom(PID, 0, narrow);
        swap(el, answer(FIX[b], kind + ' 65 mg'));
        pstate = await kept(PID, kind + ': another dose while zoomed', pstate);
        check(same(zoomOf(PID, 0), narrow), kind + ': another dose while zoomed: the zoom stays');
        check(pstate.width > w0, kind + ': another dose while zoomed: the panels widened back (' + w0 + ' → ' + pstate.width + ' px)');
        fits(PID, kind + ': another dose while zoomed');
        await zoom(PID, 0, null);
        pstate = await kept(PID, kind + ': zoom cleared', pstate);
        fits(PID, kind + ': zoom cleared');
    }

    // --- A single plot: kept already; clearing its zoom lays it out again ---
    const ONE = 'one-plot', single = document.getElementById('single');
    swap(single, answer(FIX.s_a, 'single 60 mg'));
    let sstate = await settled(ONE, 'single: first render');
    await zoom(ONE, null, narrow);
    swap(single, answer(FIX.s_b, 'single 65 mg'));
    sstate = await kept(ONE, 'single: another dose while zoomed', sstate);
    check(same(zoomOf(ONE, null), narrow), 'single: another dose while zoomed: the zoom stays');
    fits(ONE, 'single: another dose while zoomed');
    // Before, the layout made under the zoom stayed: the y title stood
    // 14 px past the drawing's left edge until the next data change.
    await zoom(ONE, null, null);
    sstate = await kept(ONE, 'single: zoom cleared', sstate);
    fits(ONE, 'single: zoom cleared');

    check(uncaught.length === 0, 'uncaught errors: ' + uncaught.join(' | '));
    check(logged.length === 0, 'console errors: ' + logged.join(' | '));
    return {checks, failures};
})().catch(e => ({checks: 0, failures: [String(e && e.stack || e)]})).then(report => {
    document.getElementById('aov-zoomed-stack-results').textContent = JSON.stringify(report);
});
