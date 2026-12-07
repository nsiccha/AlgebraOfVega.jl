// Plots in a tabset panel that was hidden when they rendered. The page opens
// with `?tab=hidden`: the tabset's restore script runs while the page is
// parsed, before any plot renders (AoV._afterParse), so the `hidden` panel's
// plots render into it shown and the `shown` panel's plot renders hidden, into
// a container that offers no width. Once a panel shows, its plots fill it — a
// plain single view too, which no ResizeObserver watched before — and a plot
// re-embedded while hidden (a theme change, `update_spec`) re-sizes when the
// panel shows again at the width it had before. While hidden, a single view
// draws at the same 400px fallback as a layered plot, and no plot logs a
// console warning: a hidden single view used to keep `width: "container"`,
// and Vega-Lite warned `Width "container" only works well with autosize
// "fit" or "fit-x".` (snag embedded-a-singl-467c87d4).
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    // Installed before the plots embed (they render once the parse finishes),
    // so every view's logger forwards through these.
    const warnings = [];
    const warn = console.warn.bind(console), error = console.error.bind(console);
    console.warn = function () { warnings.push(Array.from(arguments).join(' ')); warn.apply(null, arguments); };
    console.error = function () { warnings.push(Array.from(arguments).join(' ')); error.apply(null, arguments); };
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
    async function ready(id, previous) {
        for (let i = 0; i < 300; i++) {
            const view = AoV.views[id];
            if (view && view !== previous && !AoV._inFlight[id]) return view;
            await pause(10);
        }
        throw new Error(id + ': embed did not complete');
    }
    const el = id => document.getElementById(id);
    const canvasWidth = id => el(id).querySelector('canvas.marks').clientWidth;
    const offered = id => el(id).parentElement.clientWidth;
    const panels = Array.from(document.querySelectorAll('.tabset > .tab-panel'));
    const show = name => panels.forEach(p => p.classList.toggle('u-hidden', p !== el(name).closest('.tab-panel')));
    // What the ResizeObserver does when the panel's layout changes, called the
    // way it calls it: headless virtual time delivers its notifications after
    // load unreliably (fit_width.js). Synchronous, so it runs before an
    // observer notification for the same change can.
    function observe(id) {
        const before = AoV.views[id];
        const resized = AoV._measurableAgain(id, el(id)) && AoV._resizeReembed(id);
        return {resized, done: resized ? ready(id, before) : Promise.resolve()};
    }
    async function observed(id) {
        const o = observe(id);
        await o.done;
        return o.resized;
    }

    try {
        for (const id of ['hp-shown', 'hp-shown-single', 'hp-layered', 'hp-single', 'hp-wrap', 'hp-wrap-single']) await ready(id);
        // The shown-on-load panel's ResizeObserver re-sizes its plots; let it settle.
        await pause(600);
        check(!el('hp-layered').closest('.tab-panel').classList.contains('u-hidden'),
            'the ?tab=hidden panel is not shown');
        for (const id of ['hp-layered', 'hp-single']) {
            const w = canvasWidth(id), budget = offered(id);
            check(w > budget - 40 && w <= budget, id + ' is ' + w + 'px wide in a ' + budget + 'px panel');
        }
        for (const id of ['hp-layered', 'hp-single']) check(!AoV._unmeasured[id], id + ' still waits for a width');

        // The panel the restore script hid before its plots rendered: each
        // plot waits at its fallback, a single view too, and fills the panel
        // once it shows.
        for (const id of ['hp-shown', 'hp-shown-single']) {
            check(AoV._unmeasured[id] === true, id + ' rendered in a hidden panel is not marked unmeasured');
            check(AoV.views[id].width() === 400,
                id + ' hidden width ' + AoV.views[id].width() + ', expected its 400px fallback');
        }
        show('hp-shown');
        const revealed = ['hp-shown', 'hp-shown-single'].map(id => [id, observe(id)]);
        for (const [id, o] of revealed) {
            check(o.resized, id + ' did not re-size when its panel was shown');
            await o.done;
            const w = canvasWidth(id), budget = offered(id);
            check(w > budget - 40 && w <= budget, id + ' is ' + w + 'px wide in a ' + budget + 'px panel once shown');
            check(!AoV._unmeasured[id], id + ' still waits for a width once shown');
        }

        // Hidden again, re-embedded there, then shown at the width it had.
        for (const id of ['hp-layered', 'hp-single']) {
            const before = AoV.views[id];
            AoV._reembeds[id]();
            await ready(id, before);
            check(AoV._unmeasured[id] === true, id + ' re-embedded while hidden is not marked unmeasured');
        }
        check(!(await observed('hp-shown')), 'the shown plot re-embeds on an unchanged container');
        show('hp-layered');
        check(AoV.views['hp-layered'].width() === 400,
            'hp-layered hidden width ' + AoV.views['hp-layered'].width() + ', expected its 400px fallback');
        check(AoV.views['hp-single'].width() === 400,
            'hp-single hidden width ' + AoV.views['hp-single'].width() + ', expected its 400px fallback');
        const shown = ['hp-layered', 'hp-single'].map(id => [id, observe(id)]);
        for (const [id, o] of shown) {
            check(o.resized, id + ' did not re-size when its panel was shown');
            await o.done;
            const w = canvasWidth(id), budget = offered(id);
            check(w > budget - 40 && w <= budget, id + ' is ' + w + 'px wide in a ' + budget + 'px panel after showing again');
            check(!AoV._unmeasured[id], id + ' still waits for a width after showing again');
            check(!(await observed(id)), id + ' re-sizes again with no change');
        }

        // A container that shrink-wraps the plot still offers no width when
        // shown: the plot keeps its fallback and nothing re-embeds in a loop.
        for (const id of ['hp-wrap', 'hp-wrap-single']) {
            check(AoV._unmeasured[id] === true, id + ': shrink-wrapped plot is not marked unmeasured');
            check(!(await observed(id)), id + ': shrink-wrapped plot re-embeds although its container offers no width');
            check(AoV.views[id].width() === 400, id + ': shrink-wrapped plot width ' + AoV.views[id].width());
        }
    } catch (error) {
        failures.push(error.stack || String(error));
    }
    check(warnings.length === 0, 'console warnings: ' + JSON.stringify(warnings));
    const result = document.createElement('pre');
    result.id = 'aov-fit-width-hidden-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.append(result);
    document.title = failures.length ? 'FAIL' : 'PASS';
})();
