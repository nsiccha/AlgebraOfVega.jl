// What a figure's real ⬇ CSV button downloads and its "Show data" pane lists.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const same = (got, want, message) => check(JSON.stringify(got) === JSON.stringify(want),
        message + ': ' + JSON.stringify(got) + ', not ' + JSON.stringify(want));
    const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
    async function ready(id) {
        for (let i = 0; i < 500; i++) {
            if (AoV.views && AoV.views[id] && !AoV._inFlight[id]) return;
            await sleep(10);
        }
        throw new Error(id + ': embed did not complete');
    }
    // A figure's CSV entries, in its menu or its caption row.
    const entriesOf = id => [...document.querySelectorAll('button[data-aov-csv="' + id + '"]')];
    const wordsOf = id => entriesOf(id).map(b => b.textContent);
    // The files the figure's CSV entries give, one click on each, as a script
    // clicks them in a closed menu. Each click must start exactly one download,
    // counted where every download starts, an `<a download>` activation:
    // Chromium drops a page's downloads after the tenth within a second, and
    // desktop Chrome asks before a second one from one click.
    function csvOf(id) {
        const got = [], per = [], real = AoV._triggerDownload, anchor = HTMLAnchorElement.prototype.click;
        let starts = 0;
        AoV._triggerDownload = function (text, filename) {
            const lines = text.split('\n');
            got.push({filename, header: lines[0].split(','), rows: lines.length - 1, text});
            return real.apply(this, arguments);
        };
        HTMLAnchorElement.prototype.click = function () { if (this.hasAttribute('download')) starts++; };
        try {
            for (const b of entriesOf(id)) {
                const before = starts;
                b.click();
                per.push(starts - before);
            }
        } finally {
            AoV._triggerDownload = real;
            HTMLAnchorElement.prototype.click = anchor;
        }
        check(per.length > 0 && per.every(n => n === 1), id + ': one download per CSV click: ' + JSON.stringify(per));
        return got;
    }
    // What the runtime gives when app code calls it directly.
    function callOf(...args) {
        const got = [], warned = [], real = AoV._triggerDownload, warn = console.warn;
        AoV._triggerDownload = (text, filename) => got.push(filename);
        console.warn = (...a) => warned.push(a.join(' '));
        try { AoV.downloadPlotData(...args); } finally { AoV._triggerDownload = real; console.warn = warn; }
        return {got, warned};
    }
    // What the figure's "Show data" pane lists, freshly rendered.
    function paneOf(id) {
        const details = document.getElementById(id).closest('figure').querySelector('details.aov-data-preview');
        const body = details.querySelector('.aov-data-raw-body');
        delete body.dataset.aovRendered;
        AoV._lazyRenderDataView(details, 'raw');
        return {
            headings: [...body.querySelectorAll('h6')].map(h => h.textContent),
            rows: [...body.querySelectorAll('table tbody')].map(t => t.children.length),
        };
    }
    // The column headings of each table the "Show data" pane lists.
    function paneColumnsOf(id) {
        const details = document.getElementById(id).closest('figure').querySelector('details.aov-data-preview');
        const body = details.querySelector('.aov-data-raw-body');
        delete body.dataset.aovRendered;
        AoV._lazyRenderDataView(details, 'raw');
        return [...body.querySelectorAll('table')].map(t => [...t.querySelectorAll('thead th')].map(th => th.textContent));
    }
    // The pane and the files list the same columns, in the same order. The pane
    // says what a column AoV computed holds; the file keeps its name.
    const said = {__point__: 'Median', __median__: 'Median'};
    const read = c => said[c] || c.replace(/^(lo|hi)_0_(\d+)_$/, (m, end, p) =>
        Number('0.' + p) * 100 + '% ' + (end === 'lo' ? 'lower' : 'upper'));
    const agree = (id, files, message) => same(paneColumnsOf(id), files.map(f => f.header.map(read)), message + ': pane and CSV columns');
    const names = files => files.map(f => f.filename);
    const counts = files => files.map(f => f.rows);

    try {
        for (const id of ['x-map', 'x-coloured', 'x-outline', 'x-two', 'x-labelled', 'x-one', 'x-facet', 'x-sparse',
                          'x-many', 'x-plain', 'x-change', 'x-bands', 'x-draws-interval', 'x-draws-ribbon',
                          'x-named', 'x-named-labelled',
                          'x-counted', 'x-names-line', 'x-all-context', 'x-facet-line',
                          'x-beside', 'x-beside-labelled', 'x-beside-own', 'x-beside-flat', 'x-flat-beside',
                          'x-flat-flat']) await ready(id);

        // The reported map: its values are the last layer's, in a table of their own.
        same(wordsOf('x-map'), ['⬇ CSV'], 'map: one CSV entry');
        let files = csvOf('x-map');
        same(names(files), ['x-map.csv'], 'map: one file under the figure\'s name');
        same(counts(files), [4], 'map: every value row');
        check(files[0].header.includes('value') && files[0].header.includes('point_key'), 'map: the value columns: ' + files[0].header);
        check(!files[0].header.includes('name'), 'map: not the region names: ' + files[0].header);
        check(!files[0].header.includes('geometry'), 'map: no looked-up geometry: ' + files[0].header);
        check(files[0].text.includes('4.5'), 'map: the values themselves');
        same(paneOf('x-map'), {headings: [], rows: [4]}, 'map: the pane lists the same rows');
        // The columns come in the table's order (snag export-column-or-b0b632be: a
        // Julia table's rows were Dicts, so the file listed them in hash order,
        // and the pane sorted them, text first).
        same(files[0].header.slice(0, 4), ['point_key', 'lon', 'lat', 'value'], 'map: the table\'s column order');
        agree('x-map', files, 'map');
        // Without a summary, the summary pane gives the same rows too.
        const pretty = document.createElement('div');
        AoV.renderPrettySummary('x-map', pretty, {});
        same([...pretty.querySelectorAll('table tbody')].map(t => t.children.length), [4], 'map: summary pane without a summary');

        // The geometry a layer looks up is a dataset, and it is read by no mark.
        const drawn = AoV._drawnDatasets('x-map');
        same(drawn.map(d => d.untagged), [false, false, true], 'map: which datasets draw values');
        const declared = AoV._results['x-map'].vgSpec.data.filter(d => !d.source).length;
        check(declared > drawn.length, 'map: a looked-up dataset is declared and not drawn from: ' + declared);

        // Live rows reach the export, as they reach the drawing.
        AoV.updateData('x-map', [
            {point_key: 'e', lon: 8.5, lat: 50.5, value: 9.25},
            {point_key: 'f', lon: 9.5, lat: 50.5, value: 8.25}], drawn[2].name);
        await sleep(50);
        files = csvOf('x-map');
        same(counts(files), [2], 'map: after a data update');
        check(files[0].text.includes('9.25'), 'map: the updated values');

        // The values colour the first layer, and the regions are context.
        files = csvOf('x-coloured');
        same(names(files), ['x-coloured.csv'], 'coloured map: one file');
        same(counts(files), [2], 'coloured map: the coloured rows');
        check(files[0].header.includes('value'), 'coloured map: the values: ' + files[0].header);

        // Nothing draws values: the button still gives what is drawn, without geometry.
        same(wordsOf('x-outline'), ['⬇ CSV · _s1', '⬇ CSV · _s2'], 'outline map: an entry per drawn dataset');
        files = csvOf('x-outline');
        same(names(files), ['x-outline__s1.csv', 'x-outline__s2.csv'], 'outline map: each drawn dataset');
        same(counts(files), [3, 1], 'outline map: rows');
        check(files.every(f => !f.header.includes('geometry')), 'outline map: no looked-up geometry');

        // Two layers that draw values, with no facets: every row of both, an
        // entry each, in the menu where the one CSV entry was.
        same(wordsOf('x-two'), ['⬇ CSV · _s1', '⬇ CSV · _s2'], 'two layers: an entry each');
        same([...document.getElementById('x-two-download-menu').children].map(b => b.textContent),
            ['⬇ CSV · _s1', '⬇ CSV · _s2', '⬇ PNG', '⬇ SVG', '⬇ HTML'], 'two layers: the menu rows');
        check(entriesOf('x-two').every(b => b.getAttribute('popovertargetaction') === 'hide' &&
            b.getAttribute('data-aov-csv-text') === '⬇ CSV'), 'two layers: entries close the menu and keep their words');
        files = csvOf('x-two');
        same(names(files), ['x-two__s1.csv', 'x-two__s2.csv'], 'two layers: a file each');
        same(counts(files), [3, 4], 'two layers: rows');
        // Each table's own columns, in its order.
        same(files.map(f => f.header), [['x', 'y'], ['x', 'm']], 'two layers: each its own columns');
        agree('x-two', files, 'two layers');
        same(paneOf('x-two'), {headings: ['_s1', '_s2'], rows: [3, 4]}, 'two layers: the pane');

        // App code calling the runtime without a dataset still gets every file.
        same(callOf('x-two', 'x-two', {}).got, ['x-two__s1.csv', 'x-two__s2.csv'], 'two layers: a direct call');
        same(callOf('x-two', 'x-two', {}, '_s2').got, ['x-two__s2.csv'], 'two layers: a direct call for one dataset');
        const missing = callOf('x-two', 'x-two', {}, '_s9');
        check(missing.got.length === 0 && missing.warned.some(w => w.includes('no dataset')), 'an unknown dataset warns: ' + JSON.stringify(missing));

        // Opening the menu rebuilds its entries.
        const twoMenu = document.getElementById('x-two-download-menu');
        entriesOf('x-two')[1].remove();
        twoMenu.showPopover();
        same(wordsOf('x-two'), ['⬇ CSV · _s1', '⬇ CSV · _s2'], 'two layers: rebuilt when the menu opens');
        twoMenu.hidePopover();

        // `layer_labels` reads the same as on a faceted figure.
        same(wordsOf('x-labelled'), ['⬇ CSV · _s1', '⬇ CSV · Modell'], 'labels: the entries');
        files = csvOf('x-labelled');
        same(names(files), ['x-labelled__s1.csv', 'x-labelled_Modell.csv'], 'labels: file names');
        same(paneOf('x-labelled'), {headings: ['_s1', 'Modell'], rows: [3, 4]}, 'labels: the pane');

        // One layer: as ever.
        same(wordsOf('x-one'), ['⬇ CSV'], 'one layer: one entry');
        files = csvOf('x-one');
        same(names(files), ['x-one.csv'], 'one layer: its name');
        same(counts(files), [3], 'one layer: rows');
        same(files[0].header, ['x', 'y'], 'one layer: columns');
        agree('x-one', files, 'one layer');
        same(paneOf('x-one'), {headings: [], rows: [3]}, 'one layer: the pane');

        // Facets: a merged dataset, its sources apart. The text layer's source is a
        // note, as on a map, and the column that tells the sources apart stays out.
        files = csvOf('x-facet');
        same(names(files), ['x-facet__s1.csv', 'x-facet__s2.csv'], 'facets: the sources that draw values');
        same(counts(files), [3, 2], 'facets: rows');
        check(files.every(f => !f.header.includes('__src')), 'facets: no __src column');
        // Merged into one dataset, each source keeps its own table's order.
        same(files.map(f => f.header), [['x', 'y', 'g'], ['x', 'y', 'g']], 'facets: each source in its table\'s order');
        agree('x-facet', files, 'facets');
        same(paneOf('x-facet').rows, [3, 2], 'facets: the pane');

        // A sparse grid's pad rows only hold its cells.
        files = csvOf('x-sparse');
        check(AoV.views['x-sparse'].data('source_0').some(r => r.__aov_pad === true), 'sparse: the fixture has pad rows');
        check(files.every(f => !f.header.includes('__aov_pad') && !f.text.includes('true')), 'sparse: no pad rows in the file');

        // Twelve datasets: an entry each, so no file is past Chromium's ten
        // downloads a second.
        const twelve = Array.from({length: 12}, (_, k) => '_s' + (k + 1));
        same(wordsOf('x-many'), twelve.map(s => '⬇ CSV · ' + s), 'twelve datasets: an entry each');
        files = csvOf('x-many');
        same(names(files), twelve.map(s => 'x-many_' + s + '.csv'), 'twelve datasets: every file, one per click');
        same(counts(files), twelve.map(() => 2), 'twelve datasets: rows');

        // download_menu=false: the entries are buttons in the caption row.
        const plain = entriesOf('x-plain');
        same(wordsOf('x-plain'), ['⬇ CSV · _s1', '⬇ CSV · _s2'], 'no menu: an entry each');
        check(!document.getElementById('x-plain-download-menu') &&
            plain.every(b => b.parentElement.classList.contains('caption-actions') && b.classList.contains('caption-action')),
            'no menu: the entries are caption-row buttons');
        same(names(csvOf('x-plain')), ['x-plain__s1.csv', 'x-plain__s2.csv'], 'no menu: the files');

        // A data change that empties a dataset leaves one entry, under the
        // figure's name; rows back, an entry each again.
        const model = AoV._drawnDatasets('x-change')[1].name;
        AoV.updateData('x-change', [], model);
        await sleep(50);
        same(wordsOf('x-change'), ['⬇ CSV'], 'data change: one dataset left, one entry');
        same(names(csvOf('x-change')), ['x-change.csv'], 'data change: its file');
        AoV.updateData('x-change', [{x: 1, m: 5}, {x: 2, m: 6}], model);
        await sleep(50);
        same(wordsOf('x-change'), ['⬇ CSV · _s1', '⬇ CSV · _s2'], 'data change: rows back, an entry each');
        same(counts(csvOf('x-change')), [3, 2], 'data change: the new rows');
        // Rows a page sends keep their keys' order, and a key a later row adds
        // comes after the others, in the file and in the pane alike.
        AoV.updateData('x-change', [{m: 5, x: 1}, {m: 6, x: 2, note: 'late'}], model);
        await sleep(50);
        files = csvOf('x-change');
        same(files[1].header, ['m', 'x', 'note'], 'data change: the sent rows\' columns');
        check(files[1].text.split('\n')[1] === '5,1,', 'data change: a row without the later column: ' + files[1].text);
        agree('x-change', files, 'data change');

        // The report's interval rows, sent to a typed-empty named `bands=` table
        // in the order a person writes them.
        const given = ['location', 'date', 'median', 'lo95', 'hi95', 'lo50', 'hi50'];
        AoV.updateData('x-bands', [
            {location: 'Wien', date: '2026-12-01', median: 1.1, lo95: 0.7, hi95: 1.6, lo50: 0.9, hi50: 1.3},
            {location: 'Graz', date: '2026-12-01', median: 0.9, lo95: 0.5, hi95: 1.4, lo50: 0.7, hi50: 1.1}], 'R');
        await sleep(50);
        files = csvOf('x-bands');
        same(counts(files), [2], 'bands: the sent rows');
        same(files[0].header.slice(0, given.length), given, 'bands: the sent rows\' column order');
        agree('x-bands', files, 'bands');

        // Summaries computed from raw draws (todo `076s2fg`): the keys as mapped,
        // the estimate, then each interval's lower and upper bound, on every
        // Julia version, in the file and in the pane alike.
        files = csvOf('x-draws-interval');
        same(files.map(f => f.header), [['parameter', 'method', '__point__', 'lo_0_9_', 'hi_0_9_', 'lo_0_5_', 'hi_0_5_']],
            'draws interval: the summary\'s columns');
        same(counts(files), [4], 'draws interval: a row per parameter and method');
        agree('x-draws-interval', files, 'draws interval');
        files = csvOf('x-draws-ribbon');
        same(files.map(f => f.header), [['t', 'g', '__median__', 'lo_0_9_', 'hi_0_9_', 'lo_0_5_', 'hi_0_5_']],
            'draws ribbon: the summary\'s columns');
        same(counts(files), [8], 'draws ribbon: a row per x and colour');
        agree('x-draws-ribbon', files, 'draws ribbon');

        // Co-report e3a4661b: a table the page named (`data(rows; name)`) is headed
        // by its name, in its entry, its file and the pane; an unnamed one keeps
        // its place, `_s3`. The reference line marked `config(data_export=false)`
        // is drawn, but is no table of its own.
        same(wordsOf('x-named'), ['⬇ CSV · R', '⬇ CSV · obs', '⬇ CSV · _s3'], 'named tables: the entries');
        files = csvOf('x-named');
        same(names(files), ['x-named_R.csv', 'x-named_obs.csv', 'x-named__s3.csv'], 'named tables: file names');
        same(counts(files), [3, 2, 2], 'named tables: rows');
        same(files.map(f => f.header), [['x', 'm'], ['x', 'y'], ['x', 'z']], 'named tables: columns');
        same(paneOf('x-named'), {headings: ['R', 'obs', '_s3'], rows: [3, 2, 2]}, 'named tables: the pane');
        agree('x-named', files, 'named tables');
        same(callOf('x-named', 'x-named', {}, 'obs').got, ['x-named_obs.csv'], 'named tables: a direct call by name');
        const contextMarks = [];
        (function walk(marks) {
            (marks || []).forEach(m => { if (AoV._isContextStyle(m.style)) contextMarks.push(m.type); walk(m.marks); });
        })(AoV._results['x-named'].vgSpec.marks);
        same(contextMarks, ['rule'], 'named tables: the reference line is drawn, as context');
        // The name the pane shows is the one a page fills the table by.
        AoV.updateData('x-named', [{x: 1, y: 2}, {x: 2, y: 3}, {x: 3, y: 4}, {x: 4, y: 5}], 'obs');
        await sleep(50);
        same(counts(csvOf('x-named')), [3, 4, 2], 'named tables: rows sent by name');
        // Without the mark the reference line counts, as a table of its own.
        same(wordsOf('x-counted'), ['⬇ CSV · R', '⬇ CSV · obs', '⬇ CSV · _s3', '⬇ CSV · _s4'],
            'an unmarked reference line: an entry of its own');
        // `layer_labels` finds a named table by its name or by its place.
        same(wordsOf('x-named-labelled'), ['⬇ CSV · Modell', '⬇ CSV · Beobachtet', '⬇ CSV · _s3'],
            'named tables: labels by place and by name');
        files = csvOf('x-named-labelled');
        same(names(files), ['x-named-labelled_Modell.csv', 'x-named-labelled_Beobachtet.csv', 'x-named-labelled__s3.csv'],
            'named tables: labelled file names');
        same(paneOf('x-named-labelled').headings, ['Modell', 'Beobachtet', '_s3'], 'named tables: labelled pane');
        const summary = document.createElement('div');
        AoV.renderPrettySummary('x-named-labelled', summary, {labels: {obs: 'Beobachtet', _s1: 'Modell'}});
        same([...summary.querySelectorAll('h6')].map(h => h.textContent), ['Modell', 'Beobachtet', '_s3'],
            'named tables: labelled summary pane');

        // Context is given by neither rule. Names draw no values, so the figure
        // gives what it draws, without the line.
        same(wordsOf('x-names-line'), ['⬇ CSV'], 'names and a context line: one entry');
        files = csvOf('x-names-line');
        same(files.map(f => [f.filename, f.header, f.rows]), [['x-names-line.csv', ['SN_L', 'label_lon', 'label_lat', 'label_text'], 1]],
            'names and a context line: the names only');
        same(paneOf('x-names-line'), {headings: [], rows: [1]}, 'names and a context line: the pane');
        // A figure of nothing but context gives no rows, as an empty figure does.
        files = csvOf('x-all-context');
        same(files.map(f => [f.filename, f.rows]), [['x-all-context.csv', 0]], 'all context: an empty file');
        paneOf('x-all-context');
        same([...document.getElementById('x-all-context').closest('figure')
            .querySelectorAll('.aov-data-raw-body tbody')].map(t => t.textContent), ['(empty)'], 'all context: an empty pane');
        // A faceted figure merges the line's rows into its dataset as a source of
        // their own; that source is left out.
        const facetLine = AoV._drawnDatasets('x-facet-line');
        same(facetLine.map(d => Object.keys(d.shownTags).sort()), [['_s1', '_s2']], 'faceted context: one merged dataset');
        same(wordsOf('x-facet-line'), ['⬇ CSV'], 'faceted context: one entry');
        files = csvOf('x-facet-line');
        same(counts(files), [3], 'faceted context: the points only');
        check(!files[0].header.includes('level'), 'faceted context: not the line: ' + files[0].header);

        // Two plots side by side (snag side-by-side-plo-e4adf7d9): every table has
        // its own name, entry and file, counted through the figure.
        const four = ['_s1', '_s2', '_s3', '_s4'];
        const beside = (id, headings, parts, rows, headers) => {
            same(wordsOf(id), headings.map(w => '⬇ CSV · ' + w), id + ': the entries');
            const got = csvOf(id);
            same(names(got), parts.map(p => id + '_' + p + '.csv'), id + ': file names');
            same(counts(got), rows, id + ': each entry its own rows');
            same(got.map(f => f.header.filter(c => c !== 'g')), headers, id + ': each entry its own columns');
            same(paneOf(id), {headings, rows}, id + ': the pane');
        };
        const courseColumns = [['t', 'centre'], ['t', 'seen']], shareColumns = [['t', 'n'], ['t', 'centre']];
        beside('x-beside', four, four, [6, 4, 2, 8], courseColumns.concat(shareColumns));
        // An unfaceted plot beside a faceted one, in either order.
        beside('x-beside-flat', four, four, [3, 4, 2, 8], [['x', 'y'], ['x', 'm']].concat(shareColumns));
        beside('x-flat-beside', four, four, [2, 8, 3, 4], shareColumns.concat([['x', 'y'], ['x', 'm']]));
        // A label for the first plot's `_s1` names the second plot's first table too,
        // as before, with a number so that the two do not read alike.
        const twice = ['Prediction', 'Observations', 'Prediction 2', 'Observations 2'];
        beside('x-beside-labelled', twice, twice.map(w => w.replace(' ', '_')), [6, 4, 2, 8], courseColumns.concat(shareColumns));
        // A table's own label comes first. Two labels that differ only in signs a
        // file name does not take still give two files.
        beside('x-beside-own', ['Prediction', 'Observations', 'Samples', 'Samples!'],
            ['Prediction', 'Observations', 'Samples', 'Samples_'], [6, 4, 2, 8], courseColumns.concat(shareColumns));
        same(AoV._plotGroups('x-beside-own').map(g => AoV._groupFile(g, {_s1: 'A (b)', _s2: 'A [b]', _s3: 'A', _s4: 'A'})),
            ['A_b_', 'A_b__2', 'A', 'A_2'], 'files apart where the words are written alike');
        // Plots without facets were numbered through already: nothing changes.
        beside('x-flat-flat', ['Prediction', 'Observations', 'R', 'obs', '_s5'], ['Prediction', 'Observations', 'R', 'obs', '_s5'],
            [3, 4, 3, 2, 2], [['x', 'y'], ['x', 'm'], ['x', 'm'], ['x', 'y'], ['x', 'z']]);
        same(callOf('x-beside', 'x-beside', {}, '_s3').got, ['x-beside__s3.csv'], 'side by side: a direct call for one table');
        same(AoV._plotGroups('x-beside').map(g => [g.tag, g.plots]),
            [['_s1', ['concat_0']], ['_s2', ['concat_0']], ['_s1', ['concat_1']], ['_s2', ['concat_1']]], 'side by side: whose table each is');
        // A plot that loses its rows renames no table of the other.
        for (const id of ['x-beside', 'x-beside-labelled']) AoV.updateData(id, [], 'source_0');
        await sleep(50);
        beside('x-beside', ['_s3', '_s4'], ['_s3', '_s4'], [2, 8], shareColumns);
        beside('x-beside-labelled', twice.slice(2), ['Prediction_2', 'Observations_2'], [2, 8], shareColumns);

        // A view that is gone gives nothing, and says so.
        const warned = [], warn = console.warn;
        console.warn = (...a) => warned.push(a.join(' '));
        try {
            AoV.downloadPlotData('no-such-plot', 'x', {});
        } finally {
            console.warn = warn;
        }
        check(warned.some(w => w.includes('no data for')), 'a missing plot warns');
    } catch (e) {
        failures.push('threw: ' + (e && e.stack || e));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-plot-data-export-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
