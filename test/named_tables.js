// Tables a page fills by name (snag `aov-figure-table-ddcf1230`): figures
// drawn typed-empty, then filled table by table with
// `AoV.updateData(id, rows, name)`. Each table's rows reach the marks that
// draw that table and no others; `updateData(id, rows)` without a name still
// fills the figure's top-level table, also when AoV had to give it a name
// (an unnamed table beside a named one with equal rows).
(async function () {
    const F = window.AOV_FIXTURE;
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    async function ready(id) {
        for (let i = 0; i < 300; i++) {
            const view = AoV.views[id];
            if (view && !AoV._inFlight[id]) return view;
            await pause();
        }
        throw new Error(id + ': embed did not complete');
    }
    // Drawn items whose row carries `field`, of one mark type or any.
    function drawn(id, field, marktype) {
        let n = 0;
        (function walk(item) {
            if (item.mark && item.datum && typeof item.datum === 'object' &&
                    Object.prototype.hasOwnProperty.call(item.datum, field) &&
                    (!marktype || item.mark.marktype === marktype)) n++;
            (item.items || []).forEach(walk);
        })(AoV.views[id].scenegraph().root);
        return n;
    }
    // Wait until `fn()` holds (a data change redraws asynchronously).
    async function until(fn) {
        for (let i = 0; i < 200 && !fn(); i++) await pause();
    }
    const rows = (n, f) => Array.from({length: n}, (_, i) => f(i + 1));
    const eventRows = rows(F.events, i => ({transition: i + 0.5, event: 'phase ' + i}));

    try {
        // The training figure: the loss rows arrived by name through
        // `update_data(id, rows; name="losses")`; the transitions are empty.
        await ready('nt-loss');
        await until(() => drawn('nt-loss', 'step', 'line') === F.losses);
        check(drawn('nt-loss', 'step', 'line') === F.losses,
            'nt-loss: the loss line draws ' + drawn('nt-loss', 'step', 'line') + ' rows, expected ' + F.losses);
        check(drawn('nt-loss', 'transition', 'rule') === 0,
            'nt-loss: the loss rows reached the transition rules: ' + drawn('nt-loss', 'transition', 'rule'));
        check(drawn('nt-loss', 'step', 'text') + drawn('nt-loss', 'step', 'rule') === 0,
            'nt-loss: a layer other than the line draws loss rows');
        AoV.updateData('nt-loss', eventRows, 'events');
        await until(() => drawn('nt-loss', 'transition', 'text') === F.events);
        check(drawn('nt-loss', 'transition', 'rule') === F.events,
            'nt-loss: ' + drawn('nt-loss', 'transition', 'rule') + ' transition rules, expected ' + F.events);
        check(drawn('nt-loss', 'event', 'text') === F.events,
            'nt-loss: ' + drawn('nt-loss', 'event', 'text') + ' transition labels, expected ' + F.events);
        check(drawn('nt-loss', 'step', 'line') === F.losses,
            'nt-loss: after the transitions the loss line draws ' + drawn('nt-loss', 'step', 'line') + ' rows');

        // The stack: seven tables in four panels, empty, then each by name.
        await ready('nt-stack');
        const firstField = name => Object.keys(F.stack[name][0])[0];
        const names = Object.keys(F.stack);
        check(names.every(name => drawn('nt-stack', firstField(name)) === 0),
            'nt-stack: a typed-empty table draws rows');
        for (const name of names) AoV.updateData('nt-stack', F.stack[name], name);
        await until(() => names.every(name => drawn('nt-stack', firstField(name)) >= F.stack[name].length));
        for (const name of names) {
            // Each row drawn once, by its own table's marks.
            const n = drawn('nt-stack', firstField(name));
            check(n === F.stack[name].length,
                'nt-stack: table "' + name + '" draws ' + n + ' items, expected ' + F.stack[name].length);
        }

        // An unnamed loss table beside named transitions, both typed-empty:
        // AoV names the loss table, and `update_data(id, rows)` (no name)
        // filled it; the transitions stay empty until sent by name.
        await ready('nt-mixed');
        await until(() => drawn('nt-mixed', 'step', 'line') === F.losses);
        const top = (AoV._cur['nt-mixed'].spec.data || {}).name || '';
        check(/^aov_table_/.test(top), 'nt-mixed: the unnamed top-level table is named "' + top + '"');
        check(drawn('nt-mixed', 'step', 'line') === F.losses,
            'nt-mixed: the loss line draws ' + drawn('nt-mixed', 'step', 'line') + ' rows, expected ' + F.losses);
        check(drawn('nt-mixed', 'transition', 'rule') === 0,
            'nt-mixed: the unnamed table\'s rows reached the named transitions');
        AoV.updateData('nt-mixed', eventRows, 'events');
        await until(() => drawn('nt-mixed', 'transition', 'rule') === F.events);
        check(drawn('nt-mixed', 'transition', 'rule') === F.events,
            'nt-mixed: ' + drawn('nt-mixed', 'transition', 'rule') + ' transition rules, expected ' + F.events);
        check(drawn('nt-mixed', 'step', 'line') === F.losses,
            'nt-mixed: after the transitions the loss line draws ' + drawn('nt-mixed', 'step', 'line') + ' rows');

        // A figure without names, as before: `source_0`.
        await ready('nt-plain');
        await until(() => drawn('nt-plain', 'step', 'line') === F.losses);
        check(drawn('nt-plain', 'step', 'line') === F.losses,
            'nt-plain: the line draws ' + drawn('nt-plain', 'step', 'line') + ' rows, expected ' + F.losses);
        check(AoV.views['nt-plain'].data('source_0').length === F.losses,
            'nt-plain: source_0 holds ' + AoV.views['nt-plain'].data('source_0').length + ' rows');

        // A `pointinterval(bands=…)` summary beside observations (snag
        // `aov-pointinterva-686fb49a`), both typed-empty: the quantile rows came
        // by name through `update_data(id, rows; name="summary")` and draw a
        // point and two rules each; the observations stay empty until sent.
        await ready('nt-bands');
        await until(() => drawn('nt-bands', 'q50', 'symbol') === F.bands);
        check(drawn('nt-bands', 'q50', 'symbol') === F.bands,
            'nt-bands: ' + drawn('nt-bands', 'q50', 'symbol') + ' median points, expected ' + F.bands);
        check(drawn('nt-bands', 'q025', 'rule') === 2 * F.bands,
            'nt-bands: ' + drawn('nt-bands', 'q025', 'rule') + ' interval rules, expected ' + 2 * F.bands);
        check(drawn('nt-bands', 'value', 'symbol') === 0,
            'nt-bands: the quantile rows reached the observations');
        AoV.updateData('nt-bands', rows(F.bands, i => ({parameter: 'p' + i, value: i + 0.25})), 'observed');
        await until(() => drawn('nt-bands', 'value', 'symbol') === F.bands);
        check(drawn('nt-bands', 'value', 'symbol') === F.bands,
            'nt-bands: ' + drawn('nt-bands', 'value', 'symbol') + ' observations, expected ' + F.bands);
        // The tooltip's estimate row is calculated from the rows the page sent.
        let estimate = null;
        (function walk(item) {
            const e = item.datum && item.datum.__aov_estimate;
            if (estimate === null && typeof e === 'string' && e) estimate = e;
            (item.items || []).forEach(walk);
        })(AoV.views['nt-bands'].scenegraph().root);
        check(estimate !== null && /\(.+\)/.test(estimate), 'nt-bands: the estimate row reads ' + estimate);

        // A `lineribbon(bands=…)` over three x values, named "fit", carries its
        // interval drawing. Lowered with medians 1, 2, 3, it was sent 10, 20,
        // 30 by name: the ribbon draws those, and so does the interval
        // drawing the switch embeds.
        const medians = id => {
            const seen = new Set();
            (function walk(item) {
                if (item.mark && item.datum && typeof item.datum === 'object' && typeof item.datum.m === 'number')
                    seen.add(item.datum.m);
                (item.items || []).forEach(walk);
            })(AoV.views[id].scenegraph().root);
            return [...seen].sort((a, b) => a - b).join();
        };
        await ready('nt-ribbon');
        await until(() => medians('nt-ribbon') === F.ribbon.join());
        check(medians('nt-ribbon') === F.ribbon.join(), 'nt-ribbon: the ribbon draws medians ' + medians('nt-ribbon'));
        const ribbonView = AoV.views['nt-ribbon'];
        check(AoV.setRibbonView('nt-ribbon', 'intervals') === true, 'nt-ribbon: the figure has no interval drawing');
        await until(() => AoV.views['nt-ribbon'] !== ribbonView && !AoV._inFlight['nt-ribbon'] &&
            drawn('nt-ribbon', 'm', 'symbol') > 0);
        check(drawn('nt-ribbon', 'm', 'symbol') === F.ribbon.length,
            'nt-ribbon: ' + drawn('nt-ribbon', 'm', 'symbol') + ' interval points, expected ' + F.ribbon.length);
        check(medians('nt-ribbon') === F.ribbon.join(),
            'nt-ribbon: the interval drawing draws medians ' + medians('nt-ribbon'));
    } catch (e) {
        failures.push(String(e && e.stack || e));
    }
    const out = document.createElement('pre');
    out.id = 'aov-named-tables-results';
    out.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(out);
})();
