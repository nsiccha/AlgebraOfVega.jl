// A ribbon's group at one x is drawn as a point with its intervals beside the
// other groups' ribbons, and once among the bars of the interval drawing, after
// every update of the rows and every switch between the drawings.
(async function() {
    const {ready, items, sleep} = plotBrowser(), F = window.AOV_FIXTURE;
    const failures = [], samples = {};
    let checks = 0;
    function check(ok, message) { checks++; if (!ok) failures.push(message); }
    const marks = (id, type) => items(AoV.views[id], i => i.mark.marktype === type && i.mark.role === 'mark' &&
        i.datum && i.datum.med != null);
    // 'A:1+2' for a line A with one point and two intervals, each panel's apart.
    function glyphs(id) {
        const n = {};
        const add = (type, at) => marks(id, type).forEach(({item}) => {
            const key = item.datum.line + (id === 'sx-facets' || id === 'sx-beside' ? item.datum.panel : '');
            (n[key] = n[key] || [0, 0])[at]++;
        });
        add('symbol', 0);
        add('rule', 1);
        return Object.keys(n).sort().map(k => k + ':' + n[k].join('+')).join(' ');
    }
    const lines = id => [...new Set(marks(id, 'line').map(m => m.item.datum.line))].sort().join('');
    const axis = id => items(AoV.views[id], i => i.mark.role === 'axis-label').map(m => m.item.text).join();
    const legend = id => items(AoV.views[id], i => i.mark.role === 'legend-label').map(m => m.item.text).join();
    const warned = id => window.AOV_WARNINGS.filter(w => w.includes('[' + id + ']'));
    async function settled(id) { await sleep(30); return ready(id); }
    async function fill(id, rows) {
        AoV.updateData(id, rows.map(r => ({...r})), 'bands');
        await settled(id);
    }
    async function view(id, which) {
        check(AoV.setRibbonView(id, which) !== false, id + ': no ' + which + ' drawing');
        await settled(id);
    }
    function same(got, want, what) { check(got === want, what + ': drew "' + got + '", expected "' + want + '"'); }
    try {
        for (const id of ['sx-empty', 'sx-off', 'sx-known', 'sx-facets', 'sx-beside', 'sx-recolour', 'sx-plain']) await ready(id);
        same(glyphs('sx-empty'), '', 'typed-empty');

        // Three lines on one day: each once, as the glyph and as a bar.
        await fill('sx-empty', F.one_day);
        for (const which of ['ribbons', 'intervals', 'ribbons']) {
            await view('sx-empty', which);
            same(glyphs('sx-empty'), 'A:1+2 B:1+2 C:1+2', 'one day as ' + which);
        }
        // The reported gap: without the glyph nothing is there to see.
        await fill('sx-off', F.one_day);
        await view('sx-off', 'ribbons');
        same(glyphs('sx-off'), '', 'one day without the glyph');

        // One line on one day beside two ribbons, then all with several.
        await fill('sx-empty', F.one_x);
        same(glyphs('sx-empty'), 'A:1+2', 'one line on one day as ribbons');
        check(lines('sx-empty').includes('BC'), 'the other lines are ribbons: ' + lines('sx-empty'));
        await view('sx-empty', 'intervals');
        same(glyphs('sx-empty'), 'A:1+2 B:4+8 C:4+8', 'one line on one day as intervals');
        await view('sx-empty', 'ribbons');
        await fill('sx-empty', F.several);
        same(glyphs('sx-empty'), '', 'several days as ribbons');
        same(lines('sx-empty'), 'ABC', 'several days');
        // A row without an x is no second x.
        await fill('sx-empty', F.one_x.concat([{...F.one_x[0], dose: null}]));
        same(glyphs('sx-empty'), 'A:1+2', 'a row without an x');

        // The glyph's layers leave the axes and the legend alone.
        await fill('sx-off', F.several);
        await view('sx-off', 'ribbons');
        await view('sx-known', 'ribbons');
        same(glyphs('sx-known'), '', 'drawn with several days');
        same(axis('sx-known'), axis('sx-off'), 'axis labels');
        same(legend('sx-known'), legend('sx-off'), 'legend');
        await fill('sx-known', F.one_x);
        same(glyphs('sx-known'), 'A:1+2', 'drawn with several days, filled with one');

        // A line counts per panel, and only its own table's rows.
        await fill('sx-facets', F.one_panel);
        same(glyphs('sx-facets'), 'Ap:1+2', 'one day in one panel');
        samples.beside = glyphs('sx-beside');
        check(marks('sx-beside', 'rule').length === 2 &&
            marks('sx-beside', 'rule').every(m => m.item.datum.line === 'A' && m.item.datum.panel === 'p'),
            'beside observations: ' + samples.beside);

        // Another colour, another set of lines.
        await view('sx-recolour', 'ribbons');
        same(glyphs('sx-recolour'), 'A:1+2', 'before the recolour');
        // An unnamed table drawn with such a line takes the page's rows too.
        for (const [rows, want] of [[F.several, ''], [F.one_x, 'A:1+2']]) {
            AoV.updateData('sx-recolour', rows.map(r => ({...r})));
            await settled('sx-recolour');
            await view('sx-recolour', 'ribbons');
            same(glyphs('sx-recolour'), want, 'unnamed, refilled');
        }
        for (const [color, want, entries] of [['panel', '', 'p,q'], ['line', 'A:1+2', 'A,B,C'], [null, '', '']]) {
            AoV.remapEncoding('sx-recolour', {color});
            await settled('sx-recolour');
            same(glyphs('sx-recolour'), want, 'coloured by ' + color);
            same(legend('sx-recolour'), entries, 'legend by ' + color);
        }
        await view('sx-plain', 'ribbons');
        same(glyphs('sx-plain'), '', 'one line through all rows');
        AoV.remapEncoding('sx-plain', {color: 'line'});
        await settled('sx-plain');
        same(glyphs('sx-plain'), 'A:1+2', 'a first colour splits one line into three');
        same(legend('sx-plain'), 'A,B,C', 'legend of the first colour');

        samples.warnings = ['sx-empty', 'sx-known', 'sx-off', 'sx-facets', 'sx-beside', 'sx-recolour', 'sx-plain']
            .map(id => [id, warned(id).length]);
        samples.texts = [...new Set(window.AOV_WARNINGS)].slice(0, 12);
        check(warned('sx-empty').length <= warned('sx-off').length && !warned('sx-known').length,
            'warnings: ' + JSON.stringify(samples.warnings));
    } catch (e) {
        failures.push(String(e && e.stack || e));
    }
    const out = document.createElement('pre');
    out.id = 'single-x-results';
    out.textContent = JSON.stringify({checks, failures, samples});
    document.body.appendChild(out);
})();
