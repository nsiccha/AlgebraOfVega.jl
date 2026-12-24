// An in-place width correction formats no row's tooltip or description again,
// and leaves the figure a drawing at that width would be. See
// test/width_correction_texts.jl.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
    const logged = [], consoleError = console.error;
    console.error = function () { logged.push(Array.prototype.map.call(arguments, String).join(' ')); return consoleError.apply(console, arguments); };
    window.addEventListener('error', e => logged.push(String(e.message)));

    // Every tooltip and description here formats its day, and nothing else in
    // these figures calls the expression function `format` or the runtime's
    // `aovNumber`, which writes a number without a format of its own.
    let formatted = 0;
    const format = vega.expressionFunction('format');
    vega.expressionFunction('format', function () { formatted++; return format.apply(this, arguments); });
    const tooltipNumber = AoV._tooltipNumber;
    AoV._tooltipNumber = function () { formatted++; return tooltipNumber.apply(this, arguments); };
    // The width pulses the runtime ran, so a figure that needed none cannot pass.
    let pulses = 0;
    const runWidth = AoV._runWidth;
    if (runWidth) AoV._runWidth = function () { pulses++; return runWidth.apply(this, arguments); };

    const ID = 'plot', wrap = document.getElementById('wrap'), FIX = window.AOV_FIXTURES;
    const view = () => AoV.views[ID], fit = () => (AoV._computedWidths || {})[ID] || {};
    const drawing = () => document.querySelector('#' + ID + ' canvas.marks, #' + ID + ' svg.marks');
    const picture = () => { const d = drawing(); return d.tagName === 'CANVAS' ? d.toDataURL() : d.outerHTML.replace(/(clip|gradient_)\d+/g, '$1'); };
    async function settled(stage) {
        for (let i = 0; i < 400 && !(view() && !AoV._inFlight[ID] && !AoV._renderJobs[ID]); i++) await pause(25);
        await pause(200);
        check(!!view() && !!drawing(), stage + ': drawn');
    }
    async function embed(spec, opts) {
        AoV.dispose(ID);
        wrap.innerHTML = '<div class="aov-plot-area"><div id="' + ID + '"></div></div>';
        formatted = pulses = 0;
        await AoV.embed(ID, structuredClone(spec), Object.assign({actions: false}, opts));
        await settled('embed');
    }
    // What each data mark draws and says.
    const CHANNELS = ['x', 'y', 'x2', 'y2', 'width', 'height', 'fill', 'stroke', 'opacity', 'defined', 'tooltip', 'description'];
    function items() {
        const rows = [];
        (function marks(node) {
            if (node.marktype && node.marktype !== 'group') {
                if (node.role === 'mark') node.items.forEach(i => rows.push(JSON.stringify(CHANNELS.map(c => i[c] === undefined ? null : i[c]))));
                return;
            }
            (node.items || []).forEach(marks);
        })(view().scenegraph().root);
        return rows;
    }
    const same = (a, b) => a.length === b.length && a.every((r, i) => r === b[i]);

    for (const renderer of ['canvas', 'svg']) for (const name of ['vconcat', 'top', 'facet', 'encfacet', 'hconcat', 'concat']) {
        const tag = name + '/' + renderer;
        // The control: the same spec drawn once, at its final width.
        const control = {};
        for (const key of ['base', 'wide']) {
            await embed(FIX[name][key], {renderer});
            const once = {texts: formatted, pulses, items: items(), picture: picture(), width: fit().width};
            check(fit().width < fit().computed, tag + ' ' + key + ': the first drawing overshot (' + fit().computed + ' → ' + fit().width + ')');
            check(pulses > 0, tag + ' ' + key + ': corrected in place');
            formatted = pulses = 0;
            AoV._reembeds[ID]();
            await settled(tag + ' ' + key + ' control');
            check(pulses === 0, tag + ' ' + key + ': the control needs no correction (' + pulses + ')');
            check(formatted > 0 && once.texts === formatted, tag + ' ' + key + ': each text was formatted once (' +
                once.texts + ' calls, one drawing takes ' + formatted + ')');
            control[key] = {texts: formatted, items: items(), picture: picture(), width: fit().width};
            check(control[key].items.length > 0 && same(once.items, control[key].items), tag + ' ' + key + ': marks and texts equal the control\'s');
            check(once.picture === control[key].picture, tag + ' ' + key + ': drawn as the control');
        }
        // A row swap whose tick labels are wider, then narrower again.
        await embed(FIX[name].base, {renderer});
        for (const key of ['wide', 'base']) {
            const held = view();
            formatted = pulses = 0;
            await AoV.updateSpec(ID, structuredClone(FIX[name][key]));
            await settled(tag + ' swap to ' + key);
            if (view() !== held) { check(false, tag + ' swap to ' + key + ': kept the view'); continue; }
            check(formatted === control[key].texts, tag + ' swap to ' + key + ': each text was formatted once (' +
                formatted + ' calls in ' + (pulses + 1) + ' pulses, one drawing takes ' + control[key].texts + ')');
            if (fit().width === control[key].width)
                check(same(items(), control[key].items), tag + ' swap to ' + key + ': marks and texts equal a fresh drawing\'s');
            if (name === 'vconcat') check(pulses > 0 && fit().width === control[key].width,
                tag + ' swap to ' + key + ': corrected in place (' + fit().width + ' vs ' + control[key].width + ')');
        }
    }

    // --- Where nothing may be kept ---
    const texts = () => items().map(r => JSON.parse(r)[CHANNELS.indexOf('tooltip')]).filter(t => t);
    const leaf = (vg, f) => { (function walk(g) { (g.marks || []).forEach(m => m.type === 'group' ? walk(m) : f(m)); })(vg); return vg; };
    await embed(FIX.top.base);
    const day = Object.keys(texts()[0]).find(k => /Time/.test(k));
    const source = AoV._results[ID].vgSpec.data.find(d => Array.isArray(d.values) && d.values.length > 1).name;
    const width = view().signal('width');
    // The widths below are not the frame's: keep the fit from correcting them.
    delete AoV._computedWidths[ID];
    // A change somebody queued on the view and has not run yet.
    const move = vega.changeset().modify(() => true, 'day', t => t.day + 100);
    view().change(source, move);
    formatted = 0;
    await AoV._runWidth(view(), ['width'], width - 40);
    check(formatted > 0, 'queued rows: texts formatted again');
    check(texts().every(t => parseFloat(t[day]) >= 100), 'queued rows: every tooltip shows its changed row (' + JSON.stringify(texts()[0]) + ')');
    // A run already under way: the correction waits for it and still keeps.
    formatted = 0;
    const under = view().signal('width', width - 30).runAsync();
    const after = AoV._runWidth(view(), ['width'], width - 50);
    await under;
    const first = formatted;
    await after;
    check(first > 0 && formatted === first, 'run under way: the width pulse formats nothing (' + first + ', then ' + formatted + ')');
    check(view().signal('width') === width - 50, 'run under way: the width is applied');
    // Any other pulse formats as before.
    formatted = 0;
    await view().signal('width', width).resize().runAsync();
    check(formatted > 0, 'an ordinary run formats its texts');

    // A tooltip that reads the width, and one that reads a signal.
    await embed(FIX.top.base, {patch: vg => leaf(vg, m => {
        if (m.encode.update.tooltip) m.encode.update.tooltip = {signal: "{w: width, d: format(datum['day'], '')}"};
    })});
    check(pulses > 0, 'width in a tooltip: corrected in place');
    check(texts().length > 0 && texts().every(t => t.w === view().signal('width')),
        'width in a tooltip: shows the corrected width (' + JSON.stringify(texts()[0]) + ' at ' + view().signal('width') + ')');
    // Rows computed from the width, through another signal.
    await embed(FIX.top.base, {patch: vg => {
        vg.signals = (vg.signals || []).concat([{name: 'half', update: 'width / 2'}]);
        vg.data.forEach(d => { if (d.name === source) d.transform = (d.transform || []).concat([{type: 'formula', expr: 'half', as: 'h'}]); });
        return leaf(vg, m => { if (m.encode.update.tooltip) m.encode.update.tooltip = {signal: "{h: datum['h'], d: format(datum['day'], '')}"}; });
    }});
    check(pulses > 0, 'width in the rows: corrected in place');
    check(texts().length > 0 && texts().every(t => t.h === view().signal('width') / 2),
        'width in the rows: shows the corrected rows (' + JSON.stringify(texts()[0]) + ' at ' + view().signal('width') + ')');

    const own = e => AoV._readsRowOnly(e);
    ["{\"a\": format(datum[\"day\"], \"\")}", "isValid(datum.x) ? datum.x : \"\" + datum['x']", "floor(log(abs(datum.v)) / LN10)",
        "timeFormat(datum[\"t\"], '%b %d') + '; ' + join(datum.l, ' ')"].forEach(e => check(own(e), 'kept: ' + e));
    ["width", "datum.x + width", "scale('x', datum.x)", "item.x", "parent.x", "now()", "datetime()", "random()", "data('rows')",
        "aov_highlight", "format(datum.x, fmt)", "datum[key]", "{\"a\": grid}", "aovHighlighted(null, datum)", "bad ("].forEach(
        e => check(!own(e), 'not kept: ' + e));

    check(logged.length === 0, 'console errors: ' + logged.join(' | '));
    return {checks, failures};
})().catch(e => ({checks: 0, failures: [String(e && e.stack || e)]})).then(report => {
    document.getElementById('aov-width-texts-results').textContent = JSON.stringify(report);
});
