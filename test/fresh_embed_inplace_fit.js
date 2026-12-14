// Fresh embeds of runtime-sized figures apply pure-width fit corrections in
// place on the mounted Vega view (one vegaEmbed, one drawing element), while
// compiled layout remedies still re-embed. See test/fresh_embed_inplace_fit.jl.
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
    const SHAPES = window.AOV_SHAPES;
    const swap = (target, html) => htmx.swap(target, html, {swapStyle: 'innerHTML', settleDelay: 20},
        {contextElement: target});
    const shown = id => document.getElementById(id);
    const view = id => AoV.views[id];
    const fit = id => (AoV._computedWidths || {})[id] || {};
    const drawing = id => shown(id) && shown(id).querySelector('canvas.marks, svg.marks');

    function outsideTexts(id) {
        const v = view(id), d = drawing(id), w = d.clientWidth, origin = v.origin(), pad = v.padding(), out = [];
        (function walk(item, x) {
            const mark = item.mark, group = mark && mark.marktype === 'group';
            if (mark && /^(axis|legend)-(label|title)$/.test(mark.role || '')) (mark.items || []).forEach(t => {
                if (t.text === '' || t.opacity === 0 || !t.bounds) return;
                const x1 = origin[0] + (pad.left || 0) + x + t.bounds.x1;
                const x2 = origin[0] + (pad.left || 0) + x + t.bounds.x2;
                if (x1 < -0.5 || x2 > w + 0.5) out.push(String(t.text) + ' at ' + x1.toFixed(1) + '–' + x2.toFixed(1));
            });
            (item.items || []).forEach(c => walk(c, group ? x + (item.x || 0) : x));
        })(v.scenegraph().root, 0);
        return out;
    }

    function legendOrients(v) {
        const out = [];
        (function walk(item) {
            if (item.mark && item.mark.role === 'legend') { out.push(item.orient); return; }
            (item.items || []).forEach(walk);
        })(v.scenegraph().root);
        return out;
    }

    function observeMarks(root) {
        let count = 0;
        const mo = new MutationObserver(recs => {
            for (const r of recs) for (const n of r.addedNodes) {
                if (n.nodeType !== 1) continue;
                if (n.matches && n.matches('canvas.marks, svg.marks')) count++;
                else if (n.querySelectorAll) count += n.querySelectorAll('canvas.marks, svg.marks').length;
            }
        });
        mo.observe(root, {childList: true, subtree: true});
        return { stop: () => { mo.disconnect(); return count; } };
    }

    async function settled(id, stage) {
        await until(() => !!view(id) && !!shown(id) && shown(id).contains(view(id).container()) &&
            !AoV._inFlight[id] && !AoV._renderJobs[id] && !(AoV._adopting || {})[id], stage + ': settles');
        await pause(200);
        check(!!drawing(id), stage + ': drawing is present');
        return {view: view(id), el: shown(id), embeds: AOV_EMBEDS[id] || 0, width: fit(id).width};
    }

    // --- 1. Multi-panel vconcat: initial load + structural htmx swaps ---
    const ID = 'tc-plot', result = document.getElementById('result');
    let prevEmbeds = 0;
    for (const [key, stage] of [
        ['one', 'vconcat: initial 1-scenario embed'],
        ['two', 'vconcat: structural swap adding 2nd scenario + legend'],
        ['two_perc', 'vconcat: structural swap adding dashed percentile layers'],
        ['long', 'vconcat: structural swap lengthening legend labels'],
    ]) {
        const obs = observeMarks(result);
        swap(result, '<div class="answer">' + FIX[key] + '</div>');
        const st = await settled(ID, stage);
        const addedMarks = obs.stop();
        const deltaEmbeds = st.embeds - prevEmbeds;
        prevEmbeds = st.embeds;
        const f = fit(ID), d = drawing(ID);
        check(f.kind === 'vconcat', stage + ': sized as vconcat (' + f.kind + ')');
        check(f.width < f.computed, stage + ': first paint overshot and narrowed (' + f.computed + ' → ' + f.width + ' px)');
        check(deltaEmbeds === 1, stage + ': vegaEmbed ran once (got ' + deltaEmbeds + ')');
        check(addedMarks === 1, stage + ': canvas.marks inserted once (got ' + addedMarks + ')');
        check(d.clientWidth <= f.budget && d.clientWidth >= f.budget - 1,
            stage + ': drawing fits column (' + d.clientWidth + ' px vs budget ' + f.budget + ')');
        const out = outsideTexts(ID);
        check(out.length === 0, stage + ': no clipped axis/legend texts (' + JSON.stringify(out) + ')');
    }

    // Pixel-identity check: compare in-place corrected canvas against a fresh
    // re-embed compiled directly at the corrected width (`_corrections[ID]`).
    const pngInPlace = drawing(ID).toDataURL();
    const wInPlace = drawing(ID).clientWidth, hInPlace = drawing(ID).clientHeight;
    const beforeReembed = AOV_EMBEDS[ID];
    AoV._reembeds[ID]();
    await settled(ID, 'vconcat: control re-embed at corrected width');
    check(AOV_EMBEDS[ID] === beforeReembed + 1,
        'vconcat: control re-embed ran once (' + (AOV_EMBEDS[ID] - beforeReembed) + ')');
    check(drawing(ID).clientWidth === wInPlace && drawing(ID).clientHeight === hInPlace,
        'vconcat: control re-embed matches dimensions (' + drawing(ID).clientWidth + 'x' + drawing(ID).clientHeight +
        ' vs ' + wInPlace + 'x' + hInPlace + ')');
    check(drawing(ID).toDataURL() === pngInPlace,
        'vconcat: in-place corrected canvas is pixel-identical to fresh embed at corrected width');

    // A subsequent same-structure swap still adopts in place (0 embeds, same canvas node).
    const beforeAdoptEmbeds = AOV_EMBEDS[ID];
    const beforeAdoptView = view(ID);
    const beforeAdoptCanvas = drawing(ID);
    swap(result, '<div class="answer">' + FIX.long_next_dose + '</div>');
    const stAdopt = await settled(ID, 'vconcat: same-structure adopt after in-place fresh embed');
    check(stAdopt.view === beforeAdoptView, 'vconcat: adopt kept the view');
    check(stAdopt.embeds === beforeAdoptEmbeds, 'vconcat: adopt ran 0 embeds (' + (stAdopt.embeds - beforeAdoptEmbeds) + ')');
    check(drawing(ID) === beforeAdoptCanvas, 'vconcat: adopt kept the exact same canvas.marks node');

    // --- 2. Every other _widthSignals-supported fitted shape, canvas and svg ---
    const SID = 'shape-plot', wrap = document.getElementById('shape-wrap');
    const shapeKinds = [
        ['vconcat', 'vconcat'],
        ['top', 'top'],
        ['facet', 'facet'],
        ['encfacet', 'encfacet'],
        ['hconcat', 'hconcat'],
        ['concat', 'concat'],
    ];
    for (const renderer of ['canvas', 'svg']) {
        for (const [name, wantKind] of shapeKinds) {
            wrap.style.width = '1000px';
            AoV.dispose(SID);
            wrap.innerHTML = '<div class="aov-plot-area"><div id="' + SID + '"></div></div>';
            const prevE = AOV_EMBEDS[SID] || 0;
            const obs = observeMarks(wrap);
            await AoV.embed(SID, structuredClone(SHAPES[name]), {renderer, actions: false});
            await settled(SID, name + '/' + renderer);
            const addedMarks = obs.stop();
            const deltaE = (AOV_EMBEDS[SID] || 0) - prevE;
            const f = fit(SID), d = drawing(SID);
            const tag = name + '/' + renderer;
            check(f.kind === wantKind, tag + ': kind ' + f.kind + ' (expected ' + wantKind + ')');
            check(f.width < f.computed, tag + ': narrowed from ' + f.computed + ' to ' + f.width);
            check(deltaE === 1, tag + ': vegaEmbed ran once (got ' + deltaE + ')');
            check(addedMarks === 1, tag + ': .marks inserted once (got ' + addedMarks + ')');
            check(d.clientWidth <= f.budget, tag + ': fits budget (' + d.clientWidth + ' <= ' + f.budget + ')');
            const out = outsideTexts(SID);
            check(out.length === 0, tag + ': no clipped texts (' + JSON.stringify(out) + ')');
        }
    }

    // --- 3. Control: compiled layout remedy (legendTop) still re-embeds ---
    wrap.style.width = '280px';
    AoV.dispose(SID);
    wrap.innerHTML = '<div class="aov-plot-area"><div id="' + SID + '"></div></div>';
    const prevRem = AOV_EMBEDS[SID] || 0;
    await AoV.embed(SID, structuredClone(SHAPES.narrow_remedy), {renderer: 'canvas', actions: false});
    await settled(SID, 'narrow_remedy');
    const remEmbeds = (AOV_EMBEDS[SID] || 0) - prevRem;
    const remOrients = legendOrients(view(SID));
    const remFrame = wrap.querySelector('.aov-plot-area');
    check(remEmbeds >= 2, 'narrow_remedy: layout remedy still re-embeds (got ' + remEmbeds + ')');
    check(remOrients.length > 0 && remOrients[0] === 'top',
        'narrow_remedy: side legend moved to top (' + JSON.stringify(remOrients) + ')');
    check(remFrame.scrollWidth <= remFrame.clientWidth + 2,
        'narrow_remedy: fits without horizontal scroll (' + remFrame.scrollWidth + ' vs ' + remFrame.clientWidth + ')');

    check(uncaught.length === 0, 'uncaught errors: ' + uncaught.join(' | '));
    check(logged.length === 0, 'console errors: ' + logged.join(' | '));
    return {checks, failures};
})().catch(e => ({checks: 0, failures: [String(e && e.stack || e)]})).then(report => {
    document.getElementById('aov-fresh-inplace-results').textContent = JSON.stringify(report);
});
