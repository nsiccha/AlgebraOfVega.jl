(async function () {
    const failures = [];
    let checks = 0;
    const same = (got, want, message) => {
        checks++;
        if (JSON.stringify(got) !== JSON.stringify(want)) failures.push(message + ': got ' + JSON.stringify(got) + ', want ' + JSON.stringify(want));
    };
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms || 10));
    async function ready(id) {
        await pause(50);
        for (let i = 0; i < 500; i++) {
            if (AoV.views[id] && !AoV._inFlight[id]) return AoV.views[id];
            await pause();
        }
        throw new Error(id + ': embed did not complete');
    }
    // What a plot draws: its bands, the points of each line, and its symbols.
    function drawn(id) {
        const out = {bands: 0, lines: [], points: 0}, x = [];
        (function walk(item) {
            (item.items || []).forEach(m => {
                if (m.role === 'mark' && m.marktype === 'area' && m.items.length) out.bands++;
                if (m.role === 'mark' && m.marktype === 'line' && m.items.length) {
                    out.lines.push(m.items.length);
                    x.push(m.items.map(i => i.datum));
                }
                if (m.role === 'mark' && m.marktype === 'symbol') out.points += m.items.length;
                walk(m);
            });
        })({items: [AoV.views[id].scenegraph().root]});
        return Object.assign(out, {data: x});
    }
    const shape = id => { const d = drawn(id); return [d.bands, d.lines, d.points]; };
    const tables = id => AoV._plotGroups(id).map(g => g.rows.length);
    const offered = id => AoV._intervalsOffered(AoV._cur[id].spec);
    const pick = kw => Object.assign({color: '', row: '', column: '', _dimensions: []}, kw);
    // The x axis under a zoom, which is then undone.
    async function zoom(id) {
        const view = AoV.views[id];
        await view.signal('grid_x', [2, 5]).signal('grid_y_hat', [0, 9]).runAsync();
        const domain = view.scale('x').domain();
        await view.signal('grid_x', null).signal('grid_y_hat', null).runAsync();
        return domain;
    }
    const row = (x, y, g, p) => ({x, z: 20 - x / 2, y, g: g || 'a', p: p || 'u'});
    try {
        for (const id of ['sm-alone', 'sm-both', 'sm-facet', 'sm-pooled', 'sm-coloured', 'sm-linear', 'sm-stack', 'sm-other']) await ready(id);

        // As drawn: Julia's 200 points per line, each with its band.
        same(shape('sm-alone'), [1, [200], 0], 'alone, as drawn');
        same(shape('sm-both'), [2, [200, 200], 48], 'with points, as drawn');
        same(shape('sm-facet'), [4, [200, 200, 200, 200], 48], 'facets, as drawn');
        same(shape('sm-linear'), [2, [200, 200], 48], 'a linear fit, as drawn');
        same(shape('sm-stack'), [3, [200, 200, 200], 0], 'a stack, as drawn');
        // The data tables list the points as well as the curve.
        same(tables('sm-alone'), [48, 200], 'alone, data tables');
        same(tables('sm-both'), [48, 400], 'with points, data tables');
        same(tables('sm-facet'), [48, 800], 'facets, data tables');
        same(tables('sm-other'), [48, 9, 200], 'a table of its own, data tables');
        same(offered('sm-alone'), true, 'alone, intervals switch');

        same(await zoom('sm-alone'), [2, 5], 'alone, pan and zoom as drawn');

        // Live rows: the points are appended to the points, not to the curve.
        await AoV.views['sm-alone'].signal('grid_x', [2, 5]).signal('grid_y_hat', [0, 9]).runAsync();
        AoV.appendData('sm-alone', [row(13, 30), row(14, 31)]);
        await ready('sm-alone');
        const zoomed = ['x', 'y'].map(axis => AoV.views['sm-alone'].scale(axis).domain());
        same(zoomed, [[2, 5], [0, 9]], 'alone, the zoom a reader set before appendData');
        same(shape('sm-alone'), [0, [14], 0], 'alone, after appendData');
        same(tables('sm-alone'), [50], 'alone, data tables after appendData');
        same(offered('sm-alone'), false, 'alone, intervals switch without a band');
        same(await zoom('sm-alone'), [2, 5], 'alone, pan and zoom after appendData');
        AoV.appendData('sm-alone', [row(15, 40)]);
        await ready('sm-alone');
        same(shape('sm-alone'), [0, [15], 0], 'alone, after a second appendData');
        same(tables('sm-alone'), [51], 'alone, data tables after a second appendData');
        // A new spec from Julia brings its line and band back.
        AoV.updateSpec('sm-alone', window.AOV_SPEC);
        await ready('sm-alone');
        same(shape('sm-alone'), [1, [200], 0], 'alone, after updateSpec');
        // ... whose rows can also be swapped in place.
        const next = JSON.parse(JSON.stringify(window.AOV_SPEC));
        next.data.values = next.data.values.slice(0, 30);
        // The band holds the table, and the line refers to it.
        next.layer[0].data.values.forEach(r => { ['y_hat', 'y_lo', 'y_hi'].forEach(k => { r[k] += 1; }); });
        const view = AoV.views['sm-alone'];
        AoV.updateSpec('sm-alone', next);
        await ready('sm-alone');
        same(AoV.views['sm-alone'] === view, true, 'alone, rows swapped in place');
        same([shape('sm-alone'), tables('sm-alone')], [[1, [200], 0], [30, 200]], 'alone, after the swap');

        AoV.updateData('sm-both', [1, 2, 3, 4, 5, 6].map(x => row(x, 2 * x, x % 2 ? 'a' : 'b')));
        await ready('sm-both');
        same(shape('sm-both'), [0, [3, 3], 6], 'with points, after updateData');

        // A legend selection stays too.
        await AoV.views['sm-coloured'].signal('legend_selection_g_legend', 'a').runAsync();
        const selected = () => AoV.views['sm-coloured'].data('legend_selection_store').map(t => t.values);
        const before = selected();
        AoV.appendData('sm-coloured', [row(13, 30)]);
        await ready('sm-coloured');
        same([before, selected(), shape('sm-coloured')], [[['a']], [['a']], [0, [13, 12], 0]], 'a legend selection after appendData');

        // Rows of one table leave the fit of another alone.
        AoV.appendData('sm-other', [row(20, 20)]);
        await ready('sm-other');
        same(shape('sm-other'), [1, [200], 49], 'a table of its own, after appendData to the points');
        AoV.updateData('sm-other', [1, 2, 3, 4, 5].map(x => ({x, y: x})), 'aov_fit_1_source');
        await ready('sm-other');
        same(shape('sm-other'), [0, [5], 49], 'a table of its own, after updateData to it');

        // The picker. The authored assignment keeps the line and the band.
        const remap = async (kw, id) => {
            id = id || 'sm-facet';
            AoV.remapEncoding(id, pick(kw));
            await ready(id);
            return shape(id);
        };
        same(await remap({color: 'g', column: 'p'}), [4, [200, 200, 200, 200], 48], 'the authored pick');
        same(await remap({color: 'p', column: 'g'}), [4, [200, 200, 200, 200], 48], 'colour and column exchanged');
        same(await remap({column: 'p'}), [0, [12, 12], 48], 'no colour');
        same(tables('sm-facet'), [48], 'no colour, data tables');
        same(await remap({color: 'g'}), [0, [12, 12], 48], 'no column');
        same(await remap({_dimensions: ['g', 'p']}), [4, [200, 200, 200, 200], 48], 'the same groups without a channel');
        same(await remap({color: 'g', column: 'p', x: 'x', y: 'y'}), [4, [200, 200, 200, 200], 48], 'the authored axes');
        same(await remap({color: 'g', column: 'p', x: 'z'}), [0, [12, 12, 12, 12], 48], 'another x');
        const z = drawn('sm-facet').data[0].map(d => d.x);
        same([Math.min(...z), Math.max(...z)], [14, 19.5], 'another x, fitted over it');
        same(await remap({color: 'g', column: 'p'}), [4, [200, 200, 200, 200], 48], 'back to the authored pick');
        // A merged table refuses raw rows, and rows that match nothing change
        // nothing: the band stays.
        const refused = [], error = console.error;
        console.error = (...a) => { refused.push(a.join(' ')); };
        AoV.appendData('sm-facet', [row(13, 30)]);
        AoV.removeData('sm-facet', ['none'], ['g']);
        console.error = error;
        await ready('sm-facet');
        same([refused.length, shape('sm-facet')], [1, [4, [200, 200, 200, 200], 48]], 'facets, after a refused appendData');
        // One fit over all rows stays one, with its band, whatever colours the points.
        same(await remap({color: 'p'}, 'sm-pooled'), [1, [200], 48], 'a pooled fit under another colour');
        same(await remap({}, 'sm-pooled'), [1, [200], 48], 'a pooled fit without a colour');
        same(await remap({column: 'p'}, 'sm-pooled'), [0, [12, 12], 48], 'a pooled fit in new panels');
        // A linear fit: the browser's line has two ends.
        same(await remap({color: 'g', x: 'x', y: 'y'}, 'sm-linear'), [2, [200, 200], 48], 'a linear fit, the authored pick');
        same(await remap({color: 'g', x: 'z'}, 'sm-linear'), [0, [2, 2], 48], 'a linear fit over another x');
        await remap({color: 'g'}, 'sm-linear');
        AoV.appendData('sm-linear', [row(13, 30), row(14, 31)]);
        await ready('sm-linear');
        same([shape('sm-linear'), Math.max(...drawn('sm-linear').data[0].map(d => d.x))], [[0, [2, 2], 50], 14],
            'a linear fit after appendData');
    } catch (error) {
        failures.push(String(error && error.stack || error));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-smooth-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
