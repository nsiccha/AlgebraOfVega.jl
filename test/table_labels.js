// The "Show summary" and "Show data" tables of captioned figures: headings,
// number texts, what a cell sorts by, the columns a page chose, and the CSV,
// which keeps the data's names and exact values.
(async function () {
    const failures = [], warned = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const same = (got, want, message) => check(JSON.stringify(got) === JSON.stringify(want),
        message + ': ' + JSON.stringify(got).slice(0, 600) + ', not ' + JSON.stringify(want).slice(0, 600));
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
    const warn = console.warn;
    console.warn = (...a) => { warned.push(a.join(' ')); warn.apply(console, a); };
    async function ready(id) {
        for (let i = 0; i < 1000; i++) {
            if (AoV.views && AoV.views[id] && !AoV._inFlight[id]) return;
            await pause(10);
        }
        throw new Error(id + ': embed did not complete');
    }
    const detailsOf = id => document.getElementById(id).closest('figure').querySelector('details.aov-data-preview');
    const bodyOf = (id, view) => {
        const details = detailsOf(id);
        details.open = true;
        AoV._lazyRenderDataView(details, view);
        return details.querySelector(view === 'raw' ? '.aov-data-raw-body' : '.aov-data-pretty-body');
    };
    const textOf = table => [...table.rows].map(tr => [...tr.cells].map(c => c.textContent));
    const tables = (id, view) => [...bodyOf(id, view).querySelectorAll('table')].map(textOf);
    const headings = (id, view) => [...bodyOf(id, view).querySelectorAll('h6')].map(h => h.textContent);
    const heads = (id, view) => tables(id, view).map(t => t[0]);
    const csvOf = id => {
        const got = [], real = AoV._triggerDownload;
        AoV._triggerDownload = text => got.push(text.split('\n'));
        try { AoV.downloadPlotData(id); } finally { AoV._triggerDownload = real; }
        return got;
    };

    try {
        for (const el of document.querySelectorAll('details.aov-data-preview')) {
            await ready(el.closest('figure').querySelector('[data-aov-plot-id]').dataset.aovPlotId);
        }

        // The reporter's figure.
        same(tables('tl-effect', 'pretty'), [[['Baujahr', 'Effekt auf die Miete (log)'],
            ['1918', '−0,048 (−0,086 bis −0,008)'], ['1943', '−0,079 (−0,120 bis −0,038)'], ['1997', '0,33 (0,25–0,40)']]], 'German summary');
        same(tables('tl-effect', 'raw'), [[['art', 'Baujahr', 'mean', 'q025', 'Effekt auf die Miete (log)', 'q975'],
            ['baujahr', '1918', '−0,048', '−0,086', '−0,048', '−0,008'],
            ['baujahr', '1943', '−0,0795', '−0,12', '−0,0785', '−0,038'],
            ['baujahr', '1997', '0,33', '0,25', '0,33', '0,4']]], 'German raw rows');
        const exact = bodyOf('tl-effect', 'raw').querySelector('tbody').rows[1].cells[1];
        check(exact.dataset.sortValue === '1943.4406779661017', 'the exact value to sort by is ' + exact.dataset.sortValue);
        same(csvOf('tl-effect')[0].slice(0, 3), ['art,wert,mean,q025,q50,q975', 'baujahr,1918,-0.048,-0.086,-0.048,-0.008',
            'baujahr,1943.4406779661017,-0.0795,-0.12,-0.0785,-0.038'], 'the CSV');

        // A page's own choice: these columns, in this order, under these labels.
        same(heads('tl-chosen', 'pretty'), [['Baujahr', 'Effekt auf die Miete (log)', 'Mittelwert']], 'chosen summary columns');
        same(tables('tl-chosen', 'raw')[0][2], ['1943', '−0,0785', '−0,0795'], 'a chosen raw row');
        check(csvOf('tl-chosen')[0][0] === 'art,wert,mean,q025,q50,q975', 'a chosen CSV has the columns ' + csvOf('tl-chosen')[0][0]);

        // Columns the figure does not draw keep their names; whole units are never
        // cut, a year and a region code are not grouped, an empty cell stays empty.
        same(tables('tl-points', 'raw'), [[['id', 'Miete (€/m²)', 'Fläche (m²)', 'n', 'jahr', 'Gemeinde', 'rest'],
            ['b', '8,211', '70,12', '120.345', '2015', '11000', ''],
            ['a', '1.234.567', '65,5', '77', '2016', '12000', '1,5'],
            ['c', '−3,812·10⁻⁵', '9999', '9999', '2014', '13000', '12.346']]], 'German scatter rows');
        same(tables('tl-points-chosen', 'raw')[0].slice(0, 2), [['Wohnungen', 'Miete (€/m²)'], ['120.345', '8,211']], 'chosen scatter columns');
        // Sorting reads the exact numbers, not the German texts.
        const points = bodyOf('tl-points', 'raw').querySelector('table');
        const ids = () => [...points.tBodies[0].rows].map(tr => tr.cells[0].textContent).join('');
        for (const [name, up] of [['Miete (€/m²)', 'cba'], ['n', 'acb'], ['Fläche (m²)', 'abc']]) {
            const th = [...points.querySelectorAll('th')].find(t => t.textContent === name);
            th.click();
            check(ids() === up, name + ' ascending gives ' + ids());
            th.click();
            check(ids() === [...up].reverse().join(''), name + ' descending gives ' + ids());
        }

        // More than 1,000 rows: the same texts and order a page at a time.
        const long = bodyOf('tl-long', 'raw').querySelector('table');
        const rows = AoV._plotGroups('tl-long')[0].rows, ns = rows.map(r => r.n);
        const german = n => n.toLocaleString('de-DE', {useGrouping: n >= 10000 ? 'always' : false});
        const cell = () => long.tBodies[0].rows[0].cells[1].textContent;
        same([...long.querySelectorAll('th')].map(t => t.textContent), ['x', 'Einwohner'], 'paged headings');
        check(cell() === german(ns[0]), 'the first paged row reads ' + cell() + ', not ' + german(ns[0]));
        long.querySelectorAll('th')[1].click();
        check(cell() === german(Math.min(...ns)), 'the smallest of all rows reads ' + cell());
        long.querySelectorAll('th')[1].click();
        check(cell() === german(Math.max(...ns)), 'the largest of all rows reads ' + cell());

        // A summary AoV computed: its columns read as what they hold.
        same(tables('tl-interval', 'pretty'), [[['Parameter', 'Effect'], ['a', '22 (11–33)'], ['b', '220 (110–330)']]], 'raw-draws summary');
        same(heads('tl-interval', 'raw'), [['Parameter', 'Median', '95% lower', '95% upper', '50% lower', '50% upper']], 'raw-draws raw columns');
        check(csvOf('tl-interval')[0][0] === 'parameter,__point__,lo_0_95_,hi_0_95_,lo_0_5_,hi_0_5_', 'raw-draws CSV: ' + csvOf('tl-interval')[0][0]);
        same(heads('tl-interval-chosen', 'pretty'), [['Effect', 'Which']], 'the value column first');
        same(heads('tl-interval-chosen', 'raw'), [['Median', '95% lower', '95% upper', '50% lower', '50% upper', 'Which']], 'the value column stands for the computed ones');
        // The estimate sorts by its number.
        const summary = bodyOf('tl-interval', 'pretty').querySelector('table');
        const effect = summary.querySelectorAll('th')[1];
        effect.click(); effect.click();
        same(textOf(summary).slice(1).map(r => r[0]), ['b', 'a'], 'the summary by descending estimate');

        // Two tables, a list each: the named one by its name, the other by its place.
        same(headings('tl-two', 'raw').length, 2, 'two raw tables are named');
        same(heads('tl-two', 'raw'), [['Dose (mg)', 'Response', 'lo', 'hi'], ['Dose (mg)', 'Response', 'note']], 'two tables');
        same(heads('tl-two-chosen', 'raw'), [['Response'], ['Seen', 'Dose (mg)']], 'two tables, a list each');

        // A figure's only table has no internal name above it, and takes a page's.
        // The reference line beside it is no table in either view.
        same([tables('tl-alone', 'raw').length, tables('tl-alone', 'pretty').length], [1, 1], 'tables of the faceted figure');
        same([headings('tl-alone', 'raw'), headings('tl-alone', 'pretty')], [[], []], 'headings of an only table');
        same([headings('tl-alone-labelled', 'raw'), headings('tl-alone-labelled', 'pretty')], [['Model'], ['Model']], 'a page\'s heading of an only table');

        // An open table follows a channel pick.
        same(heads('tl-picker', 'pretty'), [['Chain', 'Parameter', 'Effect']], 'the picker\'s table');
        const before = bodyOf('tl-picker', 'pretty').querySelector('table');
        AoV.remapEncoding('tl-picker', {color: 'parameter'});
        await pause(50);
        await ready('tl-picker');
        await pause(300);
        const after = detailsOf('tl-picker').querySelector('.aov-data-pretty-body table');
        check(after && after !== before, 'the open table was not drawn again after a pick');

        // Two plots side by side: a column reads as its own plot labels it, and one
        // its plot does not label keeps its name.
        same(headings('tl-beside', 'raw'), ['_s1', '_s2', '_s3'], 'side by side: a name each');
        same(heads('tl-beside', 'raw'), [['t', 'value', 'g'],
            ['Parameter', 'chain', 'Median', '95% lower', '95% upper', '50% lower', '50% upper'],
            ['t', 'Effect', 'Group', 'chain']], 'side by side: each its own plot\'s labels');
        same(heads('tl-beside-chosen', 'raw'), [['Time'], ['Parameter', 'chain', 'Median', '95% lower', '95% upper', '50% lower', '50% upper'],
            ['Seen']], 'side by side: a list for a table by its name');
        // The summary of the second plot goes by the same name in both panes. A table
        // without an entry of its own takes the one for its number within its plot:
        // `_s3` is the second plot's second table.
        const summaryOf = labels => {
            const into = document.createElement('div');
            AoV.renderPrettySummary('tl-beside', into, {value_label: 'value', labels: labels});
            return [[...into.querySelectorAll('h6')].map(h => h.textContent), textOf(into.querySelector('table'))[0]];
        };
        same(summaryOf({}), [['_s2', '_s3'], ['chain', 'Parameter', 'Effect']], 'side by side: the summary');
        same(summaryOf({_s2: 'Model', _s1: 'Points'}), [['Model', 'Model 2'], ['chain', 'Parameter', 'Effect']], 'side by side: the labelled summary');
        // Stacked panels that share their x axis write its title once, for both.
        same(heads('tl-stack', 'raw').map(h => h.slice(0, 2)), [['Time (h)', 'value'], ['Time (h)', 'Dose']], 'a stack on one x axis');
        same(heads('tl-stack-own', 'raw').map(h => h.slice(0, 2)), [['t', 'value'], ['Time (h)', 'Dose']], 'a stack with an x axis each');

        // A name no table has, where Julia could not check: the console says it once.
        bodyOf('tl-unknown', 'raw');
        const said = warned.filter(w => w.includes('tl-unknown'));
        check(said.length === 1 && said[0].includes('no table has a column "q5"'), 'console: ' + JSON.stringify(warned));
        same(heads('tl-unknown', 'raw'), [['Baujahr']], 'the known column is shown');
    } catch (e) {
        failures.push(String(e && e.stack || e));
    }
    const result = document.createElement('pre');
    result.id = 'aov-table-labels-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.append(result);
})();
