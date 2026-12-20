// Fresh embeds and same-structure swaps skip full-row JSON.parse(JSON.stringify)
// cloning and reuse embed-time swap plans to avoid recompiling with Vega-Lite
// on planned swaps, while failing closed on edge cases and keeping caller rows
// isolated. See test/swap_clone_budget.jl.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
    const uncaught = [], logged = [];
    window.addEventListener('error', e => uncaught.push(String(e.message)));
    const origErr = console.error;
    console.error = function () { logged.push(Array.prototype.map.call(arguments, String).join(' ')); return origErr.apply(console, arguments); };

    // Track max JSON.stringify/parse payload sizes, vegaLite.compile,
    // and vegaEmbed calls per instrumented window. Row-scale threshold is
    // calibrated against the figure's own row-blanked `_structureKey` shell
    // so shell comparisons stay below it while any full-row clone trips it.
    const counts = { strLens: [], parseLens: [], vlCompile: 0, embeds: {} };
    let recording = false;
    const origStr = JSON.stringify, origParse = JSON.parse, origCompile = vegaLite.compile, origEmbed = window.vegaEmbed;
    JSON.stringify = function () {
        const r = origStr.apply(this, arguments);
        if (recording && typeof r === 'string') counts.strLens.push(r.length);
        return r;
    };
    JSON.parse = function (s) {
        if (recording && typeof s === 'string') counts.parseLens.push(s.length);
        return origParse.apply(this, arguments);
    };
    vegaLite.compile = function () {
        if (recording) counts.vlCompile++;
        return origCompile.apply(this, arguments);
    };
    window.vegaEmbed = function (el, spec, opts) {
        const k = typeof el === 'string' ? el.slice(1) : el && el.id;
        counts.embeds[k] = (counts.embeds[k] || 0) + 1;
        return origEmbed.apply(this, arguments);
    };
    const resetCounts = () => { counts.strLens.length = 0; counts.parseLens.length = 0; counts.vlCompile = 0; };
    const over = (arr, limit) => arr.filter(n => n >= limit).length;
    const maxLen = arr => arr.length ? Math.max.apply(null, arr) : 0;

    async function until(ready, what) {
        for (let i = 0; i < 400; i++) {
            if (ready()) return true;
            await pause(25);
        }
        failures.push(what + ': timed out');
        return false;
    }
    const swap = (target, html) => htmx.swap(target, html, { swapStyle: 'innerHTML', settleDelay: 20 }, { contextElement: target });
    const shown = id => document.getElementById(id);
    const view = id => AoV.views[id];
    const drawing = id => shown(id) && shown(id).querySelector('canvas.marks, svg.marks');
    async function settled(id, stage) {
        await until(() => !!view(id) && !!shown(id) && shown(id).contains(view(id).container()) &&
            !AoV._inFlight[id] && !AoV._renderJobs[id] && !(AoV._adopting || {})[id], stage + ': settles');
        await pause(150);
        return { view: view(id), el: shown(id), canvas: drawing(id), embeds: counts.embeds[id] || 0 };
    }
    const near = (a, b) => Math.abs(a - b) <= 1e-6 * Math.max(1, Math.abs(b));
    const domClose = (got, want) => Array.isArray(got) && got.length === 2 && near(got[0], want[0]) && near(got[1], want[1]);

    const FIX = window.AOV_FIXTURES, META = window.AOV_META;

    // --- 1. Fresh embed of 3-panel 6,000-row columnar vconcat ---
    const tcHost = document.getElementById('tc-host');
    resetCounts(); recording = true;
    swap(tcHost, '<div class="answer">' + FIX.tc_a + '</div>');
    const stA = await settled('tc-plot', 'tc fresh embed');
    recording = false;

    // Positive control: the expanded spec is far larger than the row-blanked
    // `_structureKey` shell, so any row-inclusive JSON clone cleanly exceeds `rowThreshold`.
    const shellBytes = AoV._structureKey(AoV._cur['tc-plot'].spec).length;
    const expandedBytes = origStr(AoV._cur['tc-plot'].spec).length;
    const rowThreshold = shellBytes + 50 * 1024;
    check(expandedBytes > rowThreshold + 300 * 1024,
        'positive control: expanded spec (' + expandedBytes + ' B) far exceeds shell threshold (' + rowThreshold + ' B)');
    check(over(counts.strLens, rowThreshold) === 0,
        'fresh embed: 0 row-scale JSON.stringify calls (got ' + over(counts.strLens, rowThreshold) + ', max ' + maxLen(counts.strLens) + ' B vs ' + rowThreshold + ' B)');
    check(over(counts.parseLens, rowThreshold) === 0,
        'fresh embed: 0 row-scale JSON.parse calls (got ' + over(counts.parseLens, rowThreshold) + ', max ' + maxLen(counts.parseLens) + ' B)');
    check(!!AoV._swapPlans['tc-plot'], 'fresh embed: swap plan recorded');
    check(AoV._swapPlans['tc-plot'] && !!AoV._swapPlans['tc-plot'].singleDomain,
        'fresh embed: singleDomain captured for clamped log-Y panel');
    check(AoV._swapPlans['tc-plot'] && !!AoV._swapPlans['tc-plot'].singleTicks,
        'fresh embed: singleTicks captured for clamped log-Y panel 1-2-5 ticks');
    check(AoV._swapPlans['tc-plot'] && AoV._swapPlans['tc-plot'].merged.length >= 1,
        'fresh embed: shared 1-row ref line tracked in plan.merged');
    check(domClose(stA.view.scale('concat_0_y').domain(), META.dom_a),
        'fresh embed: panel 0 log domain matches 60 mg (' + origStr(stA.view.scale('concat_0_y').domain()) + ' vs ' + origStr(META.dom_a) + ')');

    // --- 2. Same-structure htmx _adopt swap (rows + panel 0 log domain change) ---
    resetCounts(); recording = true;
    swap(tcHost, '<div class="answer">' + FIX.tc_b + '</div>');
    const stB = await settled('tc-plot', 'tc _adopt swap');
    recording = false;
    check(stB.view === stA.view, '_adopt swap: kept exact Vega view');
    check(stB.el === stA.el, '_adopt swap: kept exact plot element');
    check(stB.canvas === stA.canvas, '_adopt swap: kept exact canvas.marks node');
    check(stB.embeds === stA.embeds, '_adopt swap: 0 vegaEmbed calls (got ' + (stB.embeds - stA.embeds) + ')');
    check(over(counts.strLens, rowThreshold) === 0,
        '_adopt swap: 0 row-scale JSON.stringify calls (got ' + over(counts.strLens, rowThreshold) + ', max ' + maxLen(counts.strLens) + ' B vs ' + rowThreshold + ' B)');
    check(over(counts.parseLens, rowThreshold) === 0,
        '_adopt swap: 0 row-scale JSON.parse calls (got ' + over(counts.parseLens, rowThreshold) + ')');
    check(counts.vlCompile === 0, '_adopt swap: 0 vegaLite.compile calls (got ' + counts.vlCompile + ')');
    check(domClose(stB.view.scale('concat_0_y').domain(), META.dom_b),
        '_adopt swap: panel 0 log domain updated to 85 mg (' + origStr(stB.view.scale('concat_0_y').domain()) + ' vs ' + origStr(META.dom_b) + ')');
    const maxB = Math.max.apply(null, stB.view.data('source_0').map(r => r.q50));
    check(near(maxB, META.max_b), '_adopt swap: source_0 draws 85 mg rows (max ' + maxB + ' vs ' + META.max_b + ')');

    // Control: pixels of adopted 85 mg plot match a fresh embed of 85 mg at the same width.
    const adoptedPng = stB.canvas.toDataURL();
    swap(document.getElementById('ctrl-host'), '<div class="answer">' + FIX.tc_b_ctrl + '</div>');
    const stCtrl = await settled('tc-ctrl', 'tc 85 mg control embed');
    check(stCtrl.canvas.toDataURL() === adoptedPng,
        '_adopt swap: adopted canvas is pixel-identical to fresh 85 mg embed');

    // --- 3. Same-structure AoV.updateSpec crossing a log decade (both domain AND 1-2-5 ticks change) ---
    resetCounts(); recording = true;
    const tmpDiv = document.createElement('div');
    tmpDiv.innerHTML = FIX.tc_update_c;
    const updScript = tmpDiv.querySelector('script');
    check(!!updScript, 'updateSpec fixture carries inline script');
    (0, eval)(updScript.textContent);
    const stC = await settled('tc-plot', 'tc updateSpec');
    recording = false;
    check(stC.view === stA.view, 'updateSpec: kept exact Vega view');
    check(stC.embeds === stB.embeds, 'updateSpec: 0 vegaEmbed calls');
    check(over(counts.strLens, rowThreshold) === 0,
        'updateSpec: 0 row-scale JSON.stringify calls (got ' + over(counts.strLens, rowThreshold) + ', max ' + maxLen(counts.strLens) + ' B vs ' + rowThreshold + ' B)');
    check(over(counts.parseLens, rowThreshold) === 0,
        'updateSpec: 0 row-scale JSON.parse calls (got ' + over(counts.parseLens, rowThreshold) + ')');
    check(counts.vlCompile === 0, 'updateSpec: 0 vegaLite.compile calls even across log decade tick change (got ' + counts.vlCompile + ')');
    check(domClose(stC.view.scale('concat_0_y').domain(), META.dom_c),
        'updateSpec: panel 0 log domain updated to 45 mg (' + origStr(stC.view.scale('concat_0_y').domain()) + ' vs ' + origStr(META.dom_c) + ')');
    const maxC = Math.max.apply(null, stC.view.data('source_0').map(r => r.q50));
    check(near(maxC, META.max_c), 'updateSpec: source_0 draws 45 mg rows (max ' + maxC + ' vs ' + META.max_c + ')');

    // --- 4. Light image export after swap stays isolated from the live view ---
    const svgUrl = await AoV.plotImageURL('tc-plot', 'svg', { theme: 'light' });
    const svgText = await (await fetch(svgUrl)).text();
    URL.revokeObjectURL(svgUrl);
    check(svgText.indexOf('<svg') !== -1 && svgText.length > 500, 'light image export after swap yields valid SVG');
    check(domClose(view('tc-plot').scale('concat_0_y').domain(), META.dom_c),
        'light image export leaves live view domain intact');

    // --- 5. Empty-legend fallback: emptying a coloured dataset re-embeds and drops legend ---
    const legHost = document.getElementById('leg-host');
    swap(legHost, '<div class="answer">' + FIX.leg_full + '</div>');
    const leg1 = await settled('leg-plot', 'legend full embed');
    check(!!AoV._swapPlans['leg-plot'] && AoV._swapPlans['leg-plot'].legendChecks.length > 0,
        'legend plot: swap plan records legend emptiness checks');
    resetCounts(); recording = true;
    swap(legHost, '<div class="answer">' + FIX.leg_empty + '</div>');
    const leg2 = await settled('leg-plot', 'legend empty swap');
    recording = false;
    check(leg2.embeds > leg1.embeds, 'empty-legend swap: re-embedded to drop empty legend');
    check((AoV._droppedLegends['leg-plot'] || 0) > 0, 'empty-legend swap: recorded dropped legend');
    check(over(counts.strLens, rowThreshold) === 0, 'empty-legend swap: 0 row-scale JSON.stringify calls');
    swap(legHost, '<div class="answer">' + FIX.leg_full + '</div>');
    const leg3 = await settled('leg-plot', 'legend refill swap');
    check(leg3.embeds > leg2.embeds && !AoV._droppedLegends['leg-plot'], 'legend refill: re-embedded and restored legend');

    // --- 6. Deduplicated small ref lines: fast path while equal, re-embed when diverging ---
    const dedupHost = document.getElementById('dedup-host');
    swap(dedupHost, '<div class="answer">' + FIX.dedup_a + '</div>');
    const dd1 = await settled('dedup-plot', 'dedup initial embed');
    check(!!AoV._swapPlans['dedup-plot'] && AoV._swapPlans['dedup-plot'].merged.length === 1,
        'dedup: swap plan records 1 merged small ref-line slot');
    resetCounts(); recording = true;
    swap(dedupHost, '<div class="answer">' + FIX.dedup_same + '</div>');
    const dd2 = await settled('dedup-plot', 'dedup still-equal swap');
    recording = false;
    check(dd2.view === dd1.view, 'dedup still-equal swap: kept view');
    check(counts.vlCompile === 0, 'dedup still-equal swap: 0 vegaLite.compile calls (got ' + counts.vlCompile + ')');
    swap(dedupHost, '<div class="answer">' + FIX.dedup_div + '</div>');
    const dd3 = await settled('dedup-plot', 'dedup diverging swap');
    check(dd3.embeds > dd2.embeds, 'dedup diverging swap: re-embedded when shared ref lines diverged');
    const refYs = Object.keys(dd3.view._runtime.data)
        .filter(k => /^source_\d+$/.test(k))
        .map(k => dd3.view.data(k))
        .filter(rows => rows.length === 1 && typeof rows[0].y === 'number')
        .map(rows => rows[0].y).sort((a, b) => a - b);
    check(origStr(refYs) === origStr([10, 18]),
        'dedup diverging swap: both distinct ref lines drawn (' + origStr(refYs) + ')');

    // The compiler shares equal tables even when their columns were inserted
    // in a different order. Check a fresh embed and a growing replacement,
    // then change only the last row of one panel.
    const shared = (n, offset) => ({
        vconcat: [false, true].map(reverse => ({
            data: { values: Array.from({ length: n }, (_, x) => {
                const y = x + offset;
                return reverse ? { y, x } : { x, y };
            }) },
            mark: 'line',
            encoding: { x: { field: 'x', type: 'quantitative' }, y: { field: 'y', type: 'quantitative' } }
        }))
    });
    const sharedId = 'shared-tables';
    const sharedHost = document.createElement('div');
    sharedHost.id = sharedId;
    dedupHost.appendChild(sharedHost);
    await AoV.embed(sharedId, shared(17, 0), { actions: false });
    const firstShared = await settled(sharedId, 'shared tables');
    const plan = AoV._swapPlans[sharedId];
    check(plan && plan.merged.length === 1, 'shared tables: one source for 17 rows with reordered keys');
    const larger = shared(4096, 20);
    resetCounts(); recording = true;
    AoV.updateSpec(sharedId, larger);
    const grown = await settled(sharedId, 'shared tables grow');
    recording = false;
    check(grown.view === firstShared.view && counts.vlCompile === 0,
        'shared tables: growing the data keeps the view without recompiling');
    check(maxLen(counts.strLens) < origStr(larger.vconcat[0].data.values).length,
        'shared tables: equality check does not serialize the table');
    const updated = grown.view.data('source_0');
    check(updated.length === 4096 && updated[4095].y === 4115, 'shared tables: new last row reaches Vega');
    const different = shared(4096, 20);
    different.vconcat[1].data.values[4095].y++;
    check(plan && AoV._planSwap(sharedId, grown.view, different, plan) === null,
        'shared tables: differing last row requires recompilation');
    AoV.dispose(sharedId);

    // Equal row counts alone cannot identify a source. If names distinguish
    // equal tables, picking the first match can target the wrong panel.
    const mixed = shared(32, 0);
    mixed.vconcat.unshift(shared(32, 10).vconcat[0]);
    const mixedPlan = AoV._buildSwapPlan(sharedId, mixed, vegaLite.compile(mixed).spec);
    check(mixedPlan && mixedPlan.merged.length === 1 && mixedPlan.merged[0].primary === 1,
        'shared tables: distinguish sources of the same size by content');
    const named = shared(32, 0);
    named.vconcat.push(shared(32, 0).vconcat[0]);
    named.vconcat.forEach((unit, i) => { unit.data.name = i ? 'second' : 'first'; });
    check(AoV._buildSwapPlan(sharedId, named, vegaLite.compile(named).spec) === null,
        'shared tables: ambiguous equal named datasets leave the mapping to the compiler');

    // --- 7. Single listed-tick axis change: fast path with 0 vegaLite.compile ---
    const ticksHost = document.getElementById('ticks-host');
    swap(ticksHost, '<div class="answer">' + FIX.ticks_a + '</div>');
    const tk1 = await settled('ticks-plot', 'ticks initial embed');
    const ticksRowThreshold = AoV._structureKey(AoV._cur['ticks-plot'].spec).length + 8 * 1024;
    resetCounts(); recording = true;
    swap(ticksHost, '<div class="answer">' + FIX.ticks_b + '</div>');
    const tk2 = await settled('ticks-plot', 'ticks changed swap');
    recording = false;
    check(tk2.view === tk1.view, 'ticks changed swap: kept view in place');
    check(over(counts.strLens, ticksRowThreshold) === 0 && over(counts.parseLens, ticksRowThreshold) === 0,
        'ticks changed swap: 0 row-scale JSON calls (max str ' + maxLen(counts.strLens) + ' B vs ' + ticksRowThreshold + ' B)');
    check(counts.vlCompile === 0, 'ticks changed swap: 0 vegaLite.compile calls via singleTicks (got ' + counts.vlCompile + ')');
    check(origStr(tk2.view.signal('aov_ticks_x')) === origStr([10, 20, 35, 40, 60]),
        'ticks changed swap: updated tick signal (' + origStr(tk2.view.signal('aov_ticks_x')) + ')');
    check(tk2.view.signal('aov_tick_count_x') === 5,
        'ticks changed swap: updated tick count signal (' + tk2.view.signal('aov_tick_count_x') + ')');

    // --- 8. Two fixed-domain scales: compile fallback without big JSON clone ---
    const twoHost = document.getElementById('two-host');
    swap(twoHost, '<div class="answer">' + FIX.two_a + '</div>');
    const td1 = await settled('two-plot', 'two-domain initial embed');
    const twoRowThreshold = AoV._structureKey(AoV._cur['two-plot'].spec).length + 8 * 1024;
    check(!!AoV._swapPlans['two-plot'] && AoV._swapPlans['two-plot'].singleDomain === null,
        'two-domain: singleDomain stays null when two scales fix domains');
    resetCounts(); recording = true;
    swap(twoHost, '<div class="answer">' + FIX.two_b + '</div>');
    const td2 = await settled('two-plot', 'two-domain changed swap');
    recording = false;
    check(td2.view === td1.view, 'two-domain changed swap: kept view in place');
    check(over(counts.strLens, twoRowThreshold) === 0 && over(counts.parseLens, twoRowThreshold) === 0,
        'two-domain changed swap: 0 row-scale JSON calls (max str ' + maxLen(counts.strLens) + ' B vs ' + twoRowThreshold + ' B)');
    check(counts.vlCompile === 1, 'two-domain changed swap: fell back cleanly to 1 vegaLite.compile call (got ' + counts.vlCompile + ')');
    check(domClose(td2.view.scale('y').domain(), [0, 8]) && domClose(td2.view.scale('x').domain(), [0, 10]),
        'two-domain changed swap: updated y domain while keeping x domain');

    // --- 9. Caller row isolation (array push, format.parse, raw Vega formula, Symbol(vega_id)) ---
    const isoHost = document.getElementById('iso-host');
    isoHost.innerHTML = '<div id="iso-parse"></div><div id="iso-raw"></div><div id="iso-sym"></div>';
    const parseRows = [{ x: '1', y: '2' }, { x: '3', y: '4' }];
    const parseBefore = origStr(parseRows);
    await AoV.embed('iso-parse', {
        $schema: 'https://vega.github.io/schema/vega-lite/v6.json',
        data: { values: parseRows, format: { type: 'json', parse: { x: 'number', y: 'number' } } },
        mark: 'point',
        encoding: { x: { field: 'x', type: 'quantitative' }, y: { field: 'y', type: 'quantitative' } }
    }, { actions: false });
    await settled('iso-parse', 'iso-parse embed');
    parseRows.push({ x: '9', y: '9' });
    check(AoV._origSpecs['iso-parse'].data.values.length === 2,
        'caller array mutation after embed does not affect _origSpecs');
    check(origStr(parseRows.slice(0, 2)) === parseBefore,
        'format.parse does not mutate caller row objects');

    const rawRows = [{ a: 'A', b: 1 }, { a: 'B', b: 2 }];
    const rawBefore = origStr(rawRows);
    await AoV.embed('iso-raw', {
        $schema: 'https://vega.github.io/schema/vega/v6.json',
        width: 120, height: 80,
        data: [{ name: 'source_0', values: rawRows, transform: [{ type: 'formula', expr: 'datum.b * 10', as: 'derived' }] }],
        marks: []
    }, { mode: 'vega', actions: false });
    await settled('iso-raw', 'iso-raw embed');
    check(origStr(rawRows) === rawBefore,
        'raw Vega source_0 formula transform does not mutate caller row objects');
    check(!AoV._swapPlans['iso-raw'], 'raw Vega spec does not create a VL swap plan');

    // Rows derived via Object.assign({}, origRow, ...) inherit Vega's enumerable
    // Symbol(vega_id); updateData / updateSpec / appendData / replaceData must
    // strip it so Vega's TupleStore accepts the replacement/inserted tuples.
    await AoV.embed('iso-sym', {
        $schema: 'https://vega.github.io/schema/vega-lite/v6.json',
        width: 120, height: 80,
        data: { values: [{ x: 1, y: 10 }, { x: 2, y: 20 }] },
        mark: 'point',
        encoding: { x: { field: 'x', type: 'quantitative' }, y: { field: 'y', type: 'quantitative' } }
    }, { actions: false });
    const sym1 = await settled('iso-sym', 'iso-sym embed');
    const symDerived = AoV._origSpecs['iso-sym'].data.values.map(r => Object.assign({}, r, { y: r.y + 100 }));
    AoV.updateData('iso-sym', symDerived);
    await sym1.view.runAsync();
    const afterUpdateData = sym1.view.data('source_0').map(r => r.y).sort((a, b) => a - b);
    check(afterUpdateData[0] === 110 && afterUpdateData[1] === 120,
        'updateData accepts Object.assign copies of ingested rows: ' + JSON.stringify(afterUpdateData));
    const symDerived2 = AoV._origSpecs['iso-sym'].data.values.map(r => Object.assign({}, r, { y: r.y + 200 }));
    AoV.updateSpec('iso-sym', Object.assign({}, AoV._origSpecs['iso-sym'], { data: { values: symDerived2 } }));
    const sym2 = await settled('iso-sym', 'iso-sym updateSpec');
    const afterUpdateSpec = sym2.view.data('source_0').map(r => r.y).sort((a, b) => a - b);
    check(sym2.view === sym1.view && afterUpdateSpec[0] === 210 && afterUpdateSpec[1] === 220,
        'updateSpec accepts Object.assign copies of ingested rows in place: ' + JSON.stringify(afterUpdateSpec));
    AoV.appendData('iso-sym', [Object.assign({}, AoV._origSpecs['iso-sym'].data.values[0], { x: 3, y: 300 })]);
    await sym2.view.runAsync();
    const afterAppend = sym2.view.data('source_0').map(r => r.y).sort((a, b) => a - b);
    check(afterAppend.length === 3 && afterAppend[2] === 300,
        'appendData accepts Object.assign copy of ingested row: ' + JSON.stringify(afterAppend));
    AoV.replaceData('iso-sym', [Object.assign({}, AoV._origSpecs['iso-sym'].data.values[0], { x: 1, y: 400 })], 'x');
    await sym2.view.runAsync();
    const rowX1 = sym2.view.data('source_0').find(r => r.x === 1);
    check(rowX1 && rowX1.y === 400,
        'replaceData accepts Object.assign copy of ingested row: ' + JSON.stringify(rowX1));

    // --- 10. Dispose clears _swapPlans ---
    AoV.dispose('tc-plot');
    check(!('tc-plot' in AoV._swapPlans), 'dispose removes _swapPlans entry');

    check(uncaught.length === 0, 'uncaught errors: ' + uncaught.join(' | '));
    check(logged.length === 0, 'console errors: ' + logged.join(' | '));
    return { checks, failures };
})().catch(e => ({ checks: 0, failures: [String(e && e.stack || e)] })).then(report => {
    document.getElementById('aov-swap-clone-results').textContent = JSON.stringify(report);
});
