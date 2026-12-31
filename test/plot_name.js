// Each plot's accessible name is the `aria-label` Vega writes on the element
// it draws into (`role="graphics-document"`), from the spec's `description`.
// A captioned figure supplies it (its `data-aov-description`) unless the spec
// has its own; the stored spec is left as sent, and every re-embed names the
// plot again.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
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
    const expectName = (id, view, name, when) => {
        const c = view.container();
        check(c === el(id) || el(id).contains(c), id + ' draws outside its element ' + when);
        check(c.getAttribute('role') === 'graphics-document', id + ' has role ' + c.getAttribute('role') + ' ' + when);
        check(c.getAttribute('aria-label') === name, id + ' is named ' + JSON.stringify(c.getAttribute('aria-label')) +
            ', not ' + JSON.stringify(name) + ' ' + when);
    };
    try {
        const fixture = window.AOV_FIXTURE;
        for (const [id, name] of Object.entries(fixture.names)) expectName(id, await ready(id), name, 'when drawn');
        // A plot outside a captioned figure, or in one whose caption says
        // nothing, keeps Vega's default name unless its spec gives one.
        for (const id of fixture.unnamed) expectName(id, await ready(id), 'Vega visualization', 'when drawn');
        // The name goes into the embed's copy: the spec AoV keeps (what an
        // update compares against, what the HTML download writes) is as sent.
        for (const id of ['pn-caption', 'pn-node', 'pn-pick', 'pn-facets'])
            check(!('description' in AoV._cur[id].spec), id + ' stored the description it was given');
        check(AoV._cur['pn-own'].spec.description === 'Own name', 'pn-own lost its own description');

        const sent = id => JSON.parse(JSON.stringify(AoV._cur[id].spec));
        // A structural update re-embeds, and the figure names the new view.
        let previous = AoV.views['pn-caption'];
        AoV.updateSpec('pn-caption', Object.assign(sent('pn-caption'), {height: 140}));
        expectName('pn-caption', await ready('pn-caption', previous), 'Radon nach Kreis — Median je Kreis, 2025', 'after a re-embed');
        // A description sent in an update wins; dropping it gives the
        // figure's name back.
        previous = AoV.views['pn-title'];
        AoV.updateSpec('pn-title', Object.assign(sent('pn-title'), {description: 'Updated name'}));
        expectName('pn-title', await ready('pn-title', previous), 'Updated name', 'after an update that names it');
        previous = AoV.views['pn-title'];
        const plain = sent('pn-title');
        delete plain.description;
        AoV.updateSpec('pn-title', plain);
        expectName('pn-title', await ready('pn-title', previous), 'Run times', 'after an update without a name');
        // New rows alone keep the view. The plot still takes the name its
        // figure has by then.
        previous = AoV.views['pn-alt'];
        el('pn-alt').closest('[data-aov-description]').setAttribute('data-aov-description', 'Radon, updated');
        const moved = sent('pn-alt');
        const tables = moved.data && moved.data.values ? [moved.data.values] : Object.values(moved.datasets);
        tables[0][0].y = 2.5;
        AoV.updateSpec('pn-alt', moved);
        await previous.runAsync();
        check(AoV.views['pn-alt'] === previous, 'pn-alt drew a new view for new rows');
        expectName('pn-alt', AoV.views['pn-alt'], 'Radon, updated', 'after new rows');
        // A plain AoV.embed into a captioned figure is named by it too.
        previous = AoV.views['pn-node'];
        await AoV.embed('pn-node', sent('pn-bare'), {actions: false});
        expectName('pn-node', await ready('pn-node', previous), 'Node form', 'after AoV.embed');
    } catch (e) {
        failures.push('driver error: ' + (e && e.stack || e));
    }
    const out = document.createElement('pre');
    out.id = 'aov-plot-name-results';
    out.textContent = JSON.stringify({checks: checks, failures: failures});
    document.body.append(out);
})();
