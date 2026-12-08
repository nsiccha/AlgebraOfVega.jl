// One load per data address and page (snag `geoshape-url-par-afecfe2d`):
// every layer and figure naming an address, shown or hidden, and a re-embed,
// share one fetch, while each view keeps its own tuples.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const fixture = window.AOV_FIXTURE;
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    async function ready(id, not) {
        for (let i = 0; i < 500; i++) {
            const view = AoV.views[id];
            if (view && view !== not && !AoV._inFlight[id]) return view;
            await pause();
        }
        throw new Error(id + ': embed did not complete');
    }
    // Requests the page made, counted as they are made (the page wraps
    // `fetch` before any plot embeds): Resource Timing lists a 404 whose
    // body Vega never reads only later.
    const fetches = file => window.AOV_FETCHES[file] || 0;
    function shapes(view) {
        const out = [];
        (function walk(item) {
            if (item.mark?.marktype === 'shape' && item.datum) out.push(item);
            (item.items || []).forEach(walk);
        })(view.scenegraph().root);
        return out;
    }
    // The tuples of the view's dataset whose rows pass `test`.
    function tuples(view, test) {
        for (const name of Object.keys(view._runtime.data)) {
            const rows = view.data(name);
            if (rows.length && rows.every(test)) return rows;
        }
        return [];
    }
    const isFeature = t => t.type === 'Feature' && t.geometry;

    try {
        const views = {};
        for (const id of fixture.plots) views[id] = await ready(id);

        // Every map draws its districts: the shown one, the hidden one, the
        // pair drawing the rows address, and the pair drawing a saved card's geometry.
        for (const id of ['load-a', 'load-b'])
            check(shapes(views[id]).length === 7, id + ': expected 7 shapes (3 context, 3 fill, 1 outline), got ' + shapes(views[id]).length);
        for (const id of ['load-c1', 'load-c2', 'load-saved1', 'load-saved2'])
            check(shapes(views[id]).length === 3, id + ': expected 3 districts, got ' + shapes(views[id]).length);

        // One fetch per address, however many layers and figures name it.
        check(fetches('districts.geojson') === 1, 'districts.geojson fetched ' + fetches('districts.geojson') + ' times');
        check(fetches('rows.json') === 1, 'rows.json fetched ' + fetches('rows.json') + ' times');
        check(fetches('saved.geojson') === 0, 'a preloaded address was fetched');
        check(fetches('missing.geojson') === 1, 'missing.geojson fetched ' + fetches('missing.geojson') + ' times before a re-embed');

        // Each view holds its own tuples: two figures computing a different
        // `flag` on the same fetched rows each read their own.
        const flags = id => tuples(views[id], t => 'flag' in t).map(t => t.flag);
        check(flags('load-c1').length === 4 && flags('load-c1').every(f => f === 1), 'load-c1 flags: ' + JSON.stringify(flags('load-c1')));
        check(flags('load-c2').length === 4 && flags('load-c2').every(f => f === 2), 'load-c2 flags: ' + JSON.stringify(flags('load-c2')));
        // Features are a view's own objects; only their coordinates are shared.
        const fa = tuples(views['load-a'], isFeature), fb = tuples(views['load-b'], isFeature);
        check(fa.length === 3 && fb.length === 3, 'feature datasets: ' + fa.length + ', ' + fb.length);
        check(fa.length && fb.length && fa[0] !== fb[0] && fa[0].properties !== fb[0].properties,
            'two views share a Feature object');
        check(fa.length && fb.length && fa[0].geometry.coordinates === fb[0].geometry.coordinates,
            'the views hold separate copies of one geometry\'s coordinates');

        // A re-embed (a new view: `ready` waits for one) reads the loaded
        // address, and asks again for one that failed.
        AoV.updateSpec('load-a', fixture.taller.a);
        AoV.updateSpec('load-missing', fixture.taller.missing);
        const a2 = await ready('load-a', views['load-a']);
        await ready('load-missing', views['load-missing']);
        check(shapes(a2).length === 7, 'load-a re-embedded draws ' + shapes(a2).length + ' shapes');
        check(fetches('districts.geojson') === 1, 'a re-embed fetched districts.geojson again');
        check(fetches('missing.geojson') === 2, 'a failed address was not asked again: ' + fetches('missing.geojson'));
    } catch (e) {
        failures.push(String(e && e.stack || e));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-shared-loads-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
