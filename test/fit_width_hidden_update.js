// Container-sized plots updated with `AoV.updateData` while hidden (`display:
// none`) fit their frame once shown again, with their legend inside the figure,
// and revealing a hidden plot schedules its re-embed outside the ResizeObserver
// callback so no `ResizeObserver loop completed with undelivered notifications`
// error event fires (snag hidden-geoshape-50930aa6).
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms || 10));
    const warnings = [];
    const warn = console.warn.bind(console), error = console.error.bind(console);
    console.warn = function () { warnings.push(Array.from(arguments).join(' ')); warn.apply(null, arguments); };
    console.error = function () { warnings.push(Array.from(arguments).join(' ')); error.apply(null, arguments); };
    window.addEventListener('error', e => warnings.push('window.error: ' + (e.message || e)));

    // Wrap ResizeObserver before embedding so we can invoke the runtime's real
    // `_observeResize` callback deterministically under virtual time AND verify
    // it never calls `vegaEmbed` synchronously inside the observer pass.
    const OrigRO = window.ResizeObserver;
    const roByTarget = new Map();
    window.ResizeObserver = function (cb) {
        const inner = new OrigRO(cb);
        return {
            observe(target) {
                const list = roByTarget.get(target) || [];
                list.push(cb);
                roByTarget.set(target, list);
                return inner.observe(target);
            },
            unobserve(target) { return inner.unobserve(target); },
            disconnect() {
                for (const [t, list] of roByTarget.entries()) {
                    const i = list.indexOf(cb);
                    if (i !== -1) list.splice(i, 1);
                }
                return inner.disconnect();
            },
        };
    };
    window.ResizeObserver.prototype = OrigRO.prototype;

    let embeds = 0;
    const originalEmbed = window.vegaEmbed;
    window.vegaEmbed = function (...args) {
        embeds++;
        return originalEmbed.apply(this, args);
    };

    const specs = window.AOV_HIDDEN_UPDATE;
    const el = id => document.getElementById(id);
    const wrap = id => document.getElementById('wrap-' + id);

    async function ready(id, previous) {
        for (let i = 0; i < 400; i++) {
            const view = AoV.views[id];
            if (view && view !== previous && !AoV._inFlight[id]) {
                await pause(20);
                if (AoV.views[id] === view && !AoV._inFlight[id]) return view;
            }
            await pause(10);
        }
        throw new Error(id + ': embed did not settle');
    }

    async function settle(id) {
        for (let i = 0; i < 400; i++) {
            if (AoV.views[id] && !AoV._inFlight[id]) {
                const v = AoV.views[id];
                await pause(30);
                if (AoV.views[id] === v && !AoV._inFlight[id]) return v;
            }
            await pause(10);
        }
        throw new Error(id + ': view did not settle');
    }

    function measure(id) {
        const node = el(id), area = node.closest('.aov-plot-area');
        const drawing = node.querySelector('canvas.marks, svg.marks');
        const view = AoV.views[id];
        let legX2 = null, legCount = 0;
        if (view) {
            const o = view.origin();
            (function walk(item, x) {
                const m = item.mark;
                if (m && m.role === 'legend') {
                    legCount++;
                    const x2 = o[0] + x + item.bounds.x2;
                    if (isFinite(x2)) legX2 = legX2 === null ? x2 : Math.max(legX2, x2);
                }
                const grp = m && m.marktype === 'group';
                (item.items || []).forEach(ch => walk(ch, grp ? x + (item.x || 0) : x));
            })(view.scenegraph().root, 0);
        }
        return {
            clientW: drawing ? drawing.clientWidth : 0,
            areaClientW: area ? area.clientWidth : 0,
            areaScrollW: area ? area.scrollWidth : 0,
            viewW: view ? view.width() : 0,
            legX2: legX2 === null ? null : Math.round(legX2),
            legCount,
            unmeasured: !!AoV._unmeasured[id],
        };
    }

    // Fire the ResizeObserver callbacks registered on `id`'s container and
    // verify no synchronous `vegaEmbed` happened inside the callback.
    async function triggerRevealObserver(id, label) {
        const before = AoV.views[id];
        const embedsBefore = embeds;
        const target = el(id).parentElement;
        const cbs = (roByTarget.get(target) || []).slice();
        check(cbs.length > 0, label + ': no ResizeObserver registered on container');
        for (const cb of cbs) cb([{target}]);
        check(embeds === embedsBefore,
            label + ': ResizeObserver callback triggered vegaEmbed synchronously (' + (embeds - embedsBefore) + ')');
        await pause(20);
        await ready(id, before);
        await settle(id);
    }

    const ctxAll = [{ckey: 'A'}, {ckey: 'B'}, {ckey: 'C'}];
    const ctxOne = [{ckey: 'A'}];
    const rtProv = [{geokey: 'A', id: 'a', value: 0.96}, {geokey: 'B', id: 'b', value: 1.12}];
    // Different value range / tick labels so Vega resizes the canvas during relayout while hidden.
    const rtZone = [{geokey: 'A', id: 'a', value: 0.89123}, {geokey: 'B', id: 'b', value: 1.05432}];
    const casesProv = [{geokey: 'A', id: 'a', value: 563}, {geokey: 'B', id: 'b', value: 17}];

    try {
        for (const renderer of ['canvas', 'svg']) {
            const tag = s => renderer + '/' + s;
            wrap('hu-rt').hidden = false;
            wrap('hu-cases').hidden = true;
            wrap('hu-rt-fresh').hidden = false;
            wrap('hu-layered').hidden = false;
            wrap('hu-single').hidden = false;

            await Promise.all([
                AoV.embed('hu-rt', structuredClone(specs.rt), {renderer, actions: false}),
                AoV.embed('hu-cases', structuredClone(specs.cases), {renderer, actions: false}),
                AoV.embed('hu-rt-fresh', structuredClone(specs.rt), {renderer, actions: false}),
                AoV.embed('hu-layered', structuredClone(specs.layered), {renderer, actions: false}),
                AoV.embed('hu-single', structuredClone(specs.single), {renderer, actions: false}),
            ]);
            for (const id of ['hu-rt', 'hu-cases', 'hu-rt-fresh', 'hu-layered', 'hu-single']) await settle(id);

            // 1. Initial fill while hu-rt is visible and hu-cases is hidden.
            AoV.updateData('hu-rt', ctxAll, 'context');
            AoV.updateData('hu-rt', rtProv, 'fill');
            AoV.updateData('hu-rt', [], 'selected');
            AoV.updateData('hu-cases', ctxAll, 'context');
            AoV.updateData('hu-cases', casesProv, 'fill');
            AoV.updateData('hu-cases', [], 'selected');
            // Fresh reference of the second-stage rows, never hidden.
            AoV.updateData('hu-rt-fresh', ctxOne, 'context');
            AoV.updateData('hu-rt-fresh', rtZone, 'fill');
            AoV.updateData('hu-rt-fresh', [{skey: 'A'}], 'selected');
            for (const id of ['hu-rt', 'hu-cases', 'hu-rt-fresh']) await settle(id);

            const rtStart = measure('hu-rt');
            const rtFresh = measure('hu-rt-fresh');
            check(rtStart.clientW <= 900 && rtStart.areaScrollW <= rtStart.areaClientW,
                tag('rt start fits') + ': ' + JSON.stringify(rtStart));
            check(rtStart.legCount > 0 && rtStart.legX2 <= 900,
                tag('rt start legend inside') + ': ' + JSON.stringify(rtStart));
            check(rtFresh.clientW <= 900 && rtFresh.legX2 <= 900,
                tag('rt fresh fits') + ': ' + JSON.stringify(rtFresh));
            // Control: the geoshape's legend actually narrowed the plot below computed (870).
            check(rtStart.viewW < 850, tag('rt start was fit-corrected') + ': viewW=' + rtStart.viewW);
            check(measure('hu-cases').unmeasured, tag('cases hidden stays unmeasured'));

            // 2. Hide hu-rt and show hu-cases (metric pill Rt -> 21-day cases).
            wrap('hu-rt').hidden = true;
            wrap('hu-cases').hidden = false;
            await triggerRevealObserver('hu-cases', tag('cases reveal'));
            const casesShown = measure('hu-cases');
            check(casesShown.clientW <= 900 && casesShown.areaScrollW <= casesShown.areaClientW,
                tag('cases shown fits') + ': ' + JSON.stringify(casesShown));
            check(casesShown.legCount > 0 && casesShown.legX2 <= 900,
                tag('cases shown legend inside') + ': ' + JSON.stringify(casesShown));
            check(!casesShown.unmeasured, tag('cases shown cleared unmeasured'));

            // 3. While hu-rt is hidden, update its rows so Vega fires a relayout
            // (OutbreakNow level change while viewing 21-day cases).
            let hiddenFitFired = false;
            const origFit = AoV._fitCorrection.bind(AoV);
            AoV._fitCorrection = function (id, reembed) {
                if (id === 'hu-rt' && wrap('hu-rt').hidden) hiddenFitFired = true;
                return origFit(id, reembed);
            };
            try {
                AoV.updateData('hu-rt', ctxOne, 'context');
                AoV.updateData('hu-rt', rtZone, 'fill');
                AoV.updateData('hu-rt', [{skey: 'A'}], 'selected');
                await pause(80);
            } finally {
                AoV._fitCorrection = origFit;
            }
            // Control: Vega's relayout really reached _fitCorrection while hidden.
            check(hiddenFitFired, tag('hidden relayout reached _fitCorrection'));
            const rtWhileHidden = measure('hu-rt');
            check(rtWhileHidden.unmeasured, tag('hu-rt marked unmeasured after hidden relayout'));
            check(rtWhileHidden.viewW === rtStart.viewW,
                tag('hu-rt did not widen to uncorrected width while hidden') +
                ': ' + rtWhileHidden.viewW + ' vs ' + rtStart.viewW);

            // 4. Show hu-rt again (metric pill 21-day cases -> Rt) at the same
            // 900 px width: it must fit its frame with the gradient legend inside.
            wrap('hu-cases').hidden = true;
            wrap('hu-rt').hidden = false;
            await triggerRevealObserver('hu-rt', tag('rt reveal'));
            const rtShown = measure('hu-rt');
            check(rtShown.clientW <= 900 && rtShown.areaScrollW <= rtShown.areaClientW,
                tag('rt shown fits') + ': ' + JSON.stringify(rtShown));
            check(rtShown.legCount > 0 && rtShown.legX2 <= 900,
                tag('rt shown legend inside') + ': ' + JSON.stringify(rtShown));
            check(Math.abs(rtShown.viewW - rtFresh.viewW) <= 2,
                tag('rt shown matches fresh render') + ': ' + rtShown.viewW + ' vs ' + rtFresh.viewW);
            check(!rtShown.unmeasured, tag('rt shown cleared unmeasured'));

            // Updating again while visible keeps the fit.
            AoV.updateData('hu-rt', ctxAll, 'context');
            AoV.updateData('hu-rt', rtProv, 'fill');
            AoV.updateData('hu-rt', [], 'selected');
            await settle('hu-rt');
            const rtAfter = measure('hu-rt');
            check(rtAfter.clientW <= 900 && rtAfter.legX2 <= 900 && rtAfter.areaScrollW <= rtAfter.areaClientW,
                tag('rt visible update stays fitted') + ': ' + JSON.stringify(rtAfter));

            // 5. Overflow direction: a layered plot with short labels while
            // visible receives much wider y labels & legend title entries while
            // hidden, then is shown at the same 900 px width.
            AoV.updateData('hu-layered', [
                {x: 1, y: 1, g: 'A'}, {x: 2, y: 5, g: 'A'},
                {x: 1, y: 2, g: 'B'}, {x: 2, y: 4, g: 'B'},
            ], 'pts');
            await settle('hu-layered');
            const layStart = measure('hu-layered');
            check(layStart.clientW <= 900, tag('layered start fits') + ': ' + JSON.stringify(layStart));
            wrap('hu-layered').hidden = true;
            AoV.updateData('hu-layered', [
                {x: 1, y: 100000, g: 'Much longer scenario label one'},
                {x: 2, y: 950000, g: 'Much longer scenario label one'},
                {x: 1, y: 200000, g: 'Much longer scenario label two'},
                {x: 2, y: 800000, g: 'Much longer scenario label two'},
            ], 'pts');
            await pause(80);
            check(measure('hu-layered').unmeasured, tag('layered marked unmeasured on hidden overflow'));
            wrap('hu-layered').hidden = false;
            await triggerRevealObserver('hu-layered', tag('layered reveal'));
            const layShown = measure('hu-layered');
            check(layShown.clientW <= 900 && layShown.areaScrollW <= layShown.areaClientW,
                tag('layered shown fits after wider labels') + ': ' + JSON.stringify(layShown));
            check(layShown.legX2 <= 900, tag('layered legend inside') + ': ' + JSON.stringify(layShown));
            check(layShown.viewW < layStart.viewW,
                tag('layered narrowed for wider labels') + ': ' + layShown.viewW + ' vs ' + layStart.viewW);

            // 6. Single-view plot with continuous legend updated while hidden.
            AoV.updateData('hu-single', [{x: 1, y: 1, v: 0.96}, {x: 2, y: 2, v: 1.12}], 'pts');
            await settle('hu-single');
            const sinStart = measure('hu-single');
            check(sinStart.clientW <= 900 && sinStart.legX2 <= 900,
                tag('single start fits') + ': ' + JSON.stringify(sinStart));
            wrap('hu-single').hidden = true;
            AoV.updateData('hu-single', [{x: 1, y: 10000, v: 0.89123}, {x: 2, y: 90000, v: 1.05432}], 'pts');
            await pause(80);
            check(measure('hu-single').unmeasured, tag('single marked unmeasured on hidden relayout'));
            wrap('hu-single').hidden = false;
            await triggerRevealObserver('hu-single', tag('single reveal'));
            const sinShown = measure('hu-single');
            check(sinShown.clientW <= 900 && sinShown.legX2 <= 900 && sinShown.areaScrollW <= sinShown.areaClientW,
                tag('single shown fits') + ': ' + JSON.stringify(sinShown));
        }
    } catch (err) {
        failures.push(err.stack || String(err));
    }
    check(warnings.length === 0, 'console warnings/errors: ' + JSON.stringify(warnings));
    const result = document.createElement('pre');
    result.id = 'aov-fit-width-hidden-update-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.append(result);
    document.title = failures.length ? 'FAIL' : 'PASS';
})();
