// LOCKSTEP: a captioned plot's "Show summary" pane against `plot_summary_table`.
// Each figure's pane is opened and read off the page: a heading, a caption and a
// table make one section. A table without a caption is a source without a summary,
// which the pane lists raw and `plot_summary_table` leaves out; beside one, a
// summary shows its source's own name (`_s1`, or the one a page gave its table,
// `named`), which `plot_summary_table` does not give. Where `plot_summary_table` gives a table with an empty caption (`bare`: rows
// that hold no interval), every table is a section, under its name. A key is compared
// by the exact value its cell sorts by.
(async function () {
    const failures = [];
    let figures = 0, numbers = 0, estimates = 0, checks = 0;
    const fixture = window.AOV_FIXTURE;
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    async function ready(id) {
        for (let i = 0; i < 1000; i++) {
            if (AoV.views && AoV.views[id] && !AoV._inFlight[id]) return;
            await pause();
        }
        throw new Error(id + ': embed did not complete');
    }
    function paneSections(body, bare, named) {
        const own = label => /^_s[0-9]+$/.test(label) || named.includes(label);
        const sections = [];
        const alone = body.querySelectorAll('table').length === 1;
        let label = null, caption = null;
        for (const el of body.children) {
            if (el.tagName === 'H6') {
                label = el.textContent;
            } else if (el.tagName === 'FIGCAPTION') {
                caption = el.textContent;
            } else if (el.classList.contains('aov-table-frame')) {
                const table = el.querySelector('table');
                if (caption !== null || bare) {
                    sections.push({
                        label: !alone && !bare && own(label) ? null : label, caption: caption ?? '',
                        columns: Array.from(table.querySelectorAll('thead th'), th => th.textContent),
                        rows: Array.from(table.querySelectorAll('tbody tr'),
                            tr => Array.from(tr.children, (td, i) => i < tr.children.length - 1
                                ? td.dataset.sortValue ?? td.textContent : td.textContent)),
                    });
                }
                label = null; caption = null;
            }
        }
        return sections;
    }

    const canonical = sections => JSON.stringify(sections.map(s => [s.label, s.caption, s.columns, s.rows]));

    for (const id of Object.keys(fixture.expected)) {
        try {
            await ready(id);
            const figure = document.getElementById(id).closest('figure');
            const details = figure.querySelector('details.aov-data-preview');
            // The first table's dataset: `source_0`, or the name a page gave it.
            const datasets = AoV._figureTables(id).map(t => t.dataset);
            const source = AoV.views[id].data(datasets[0]);
            const before = JSON.stringify(source);
            AoV._lazyRenderDataView(details, 'pretty');
            const got = paneSections(details.querySelector('.aov-data-pretty-body'),
                fixture.expected[id].some(s => s.caption === ''), datasets);
            checks++;
            if (JSON.stringify(source) !== before) failures.push(id + ': summary changed source rows');
            figures++;
            const gotText = canonical(got), wantText = canonical(fixture.expected[id]);
            if (fixture.axes[id]) {
                // The rows' order is the one the chart draws.
                checks++;
                const read = got[0].rows.map(r => r[0]);
                const drawn = AoV.views[id].scale(fixture.axes[id]).domain().map(String).filter(v => read.includes(v));
                if (JSON.stringify(read) !== JSON.stringify(drawn)) failures.push(id + ': rows ' + read + ' but the chart ' + drawn);
            }
            if (gotText !== wantText) failures.push(id + ': pane ' + gotText + ' but plot_summary_table ' + wantText);
        } catch (e) {
            failures.push(id + ': ' + String(e && e.stack || e));
        }
    }
    try {
        // A sparse grid's pad rows hold its cells in the view, and reach no reader.
        const isPad = r => r.__aov_pad === true;
        checks++;
        if (!AoV.views.sparse.data('source_0').some(isPad)) failures.push('sparse: the fixture has no pad rows');
        checks++;
        if (AoV._plotData('sparse').some(isPad)) failures.push('sparse: _plotData lists pad rows');
        for (const [x, p, rounded, plain] of fixture.numbers) {
            numbers++;
            const gotRounded = parseFloat(x.toPrecision(p)).toString();
            if (gotRounded !== rounded) failures.push(x + ' at ' + p + ' digits: ' + gotRounded + ' but ' + rounded);
            if (String(x) !== plain) failures.push(x + ': ' + String(x) + ' but ' + plain);
        }
        for (const id of Object.keys(fixture.estimates)) {
            const fig = AoV._tableFigure(id);
            for (const [median, lo, hi, counts, sigfigs, want] of fixture.estimates[id]) {
                estimates++;
                const got = AoV._summaryCell(fig, {median, lo, hi, counts}, sigfigs === null ? undefined : sigfigs);
                if (got !== want) failures.push(id + ' ' + JSON.stringify([median, lo, hi, counts, sigfigs]) + ': ' + got + ' but ' + want);
            }
        }
    } catch (e) {
        failures.push(String(e && e.stack || e));
    }
    const result = document.createElement('pre');
    result.id = 'aov-summary-results';
    result.textContent = JSON.stringify({figures, numbers, estimates, checks, failures});
    document.body.append(result);
})();
