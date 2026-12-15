// A reference rule without the facet field, in a three-panel `layout=` wrap
// (`fr-page`: vdraw; `fr-bare`: to_html(spec); `fr-runtime`: the lowered spec
// embedded by the runtime alone) and a three-panel `row=` facet
// (`fr-bare-row`): every figure draws three panels, none titled "undefined",
// and the rule once in each of them (snag a-wrapped-facet-b4224030).
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
    const regions = ['Coast', 'Hills', 'Islands'];
    async function runtimeView(id) {
        for (let i = 0; i < 300; i++) {
            const view = AoV.views[id];
            if (view && !AoV._inFlight[id]) return view;
            await pause(10);
        }
        throw new Error(id + ': embed did not complete');
    }
    async function bareView(id) {
        for (let i = 0; i < 300; i++) {
            const view = (window.aovBareViews || {})[id];
            if (view) return view;
            await pause(10);
        }
        throw new Error(id + ': bare embed did not complete');
    }
    // Every scenegraph item with the facet cell it is drawn in (`null` outside one).
    function items(view) {
        const out = [];
        (function visit(node, cell) {
            for (const child of (node.items || [])) {
                const inCell = child.mark && child.mark.name === 'cell' ? child : cell;
                out.push({item: child, cell: inCell});
                visit(child, inCell);
            }
        })(view.scenegraph().root, null);
        return out;
    }
    function figure(id, view) {
        const all = items(view);
        const cells = new Set(all.filter(e => e.item.mark && e.item.mark.name === 'cell').map(e => e.item));
        check(cells.size === regions.length, id + ': ' + cells.size + ' panels (expected ' + regions.length + ')');
        const texts = all.filter(e => e.item.mark && e.item.mark.marktype === 'text').map(e => String(e.item.text));
        check(texts.indexOf('undefined') === -1, id + ': a panel is titled "undefined"');
        for (const region of regions) check(texts.indexOf(region) !== -1, id + ': no panel titled ' + region);
        const rules = all.filter(e => e.item.mark && e.item.mark.marktype === 'rule' && e.item.mark.role === 'mark');
        check(rules.length === regions.length, id + ': ' + rules.length + ' reference rules (expected one per panel)');
        check(new Set(rules.map(e => e.cell)).size === regions.length && rules.every(e => cells.has(e.cell)),
            id + ': the reference rules are not one in each panel');
    }

    // Both layers use x. The second has a point in A only, so B's x
    // domain comes entirely from its first layer (faceted-layer-em-5b9be7fa).
    async function sparseLayers() {
        const rows = [{panel: 'A', x: 1}, {panel: 'A', x: 3}, {panel: 'B', x: 10}, {panel: 'B', x: 30}]
            .map(r => ({...r, __src: 'base'}));
        const flag = {panel: 'A', x: 2, __src: 'flag'};
        const layer = ['base', 'flag'].map(tag => ({
            transform: [{filter: "datum.__src === '" + tag + "'"}], mark: 'point',
            encoding: {x: {field: 'x', type: 'quantitative', scale: {zero: false, nice: false}}}
        }));
        const id = 'fr-sparse';
        document.body.appendChild(document.createElement('div')).id = id;
        const warnings = () => window.AOV_WARNINGS.filter(w => w.startsWith('[' + id + '] WARN'));
        const symbols = view => items(view).filter(e => e.item.mark && e.item.mark.marktype === 'symbol');
        await AoV.embed(id, {data: {values: rows.concat(flag)}, facet: {field: 'panel', type: 'nominal'},
            resolve: {scale: {x: 'independent'}}, spec: {width: 200, layer}});
        const view = await runtimeView(id);
        const points = symbols(view);
        check(points.length === 5 && points.filter(e => e.cell && e.item.datum.panel === 'B').length === 2,
            'sparse layer changed the point counts');
        check(points.every(e => e.item.x === ({1: 0, 2: 100, 3: 200, 10: 0, 30: 200})[e.item.datum.x]),
            'sparse layer changed a panel domain');
        check(warnings().length === 0, 'absent flag warned: ' + warnings());

        // Empty B must stay quiet while A's nonempty but invalid flag warns.
        // Spreading an embedded row copies Vega's tuple ID. updateData gives
        // the replacement a fresh ID so Vega sees the change to null.
        const replace = async values => {
            AoV.updateData(id, values);
            await view.runAsync();
        };
        await replace(rows.concat({...flag, x: null}));
        check(symbols(view).length === 4, 'invalid flag drew a point');
        check(warnings().length === 1 && warnings()[0].includes('Infinite extent for field "x"'),
            'expected just the invalid flag warning: ' + warnings());
        await replace(rows);
        check(warnings().length === 1, 'removing the flag warned: ' + warnings());
        AoV.dispose(id);

        // The same layer filter can also empty a top-level dataset.
        await AoV.embed(id, {data: {values: rows}, width: 200, layer});
        check(symbols(await runtimeView(id)).length === 4 && warnings().length === 1,
            'unfaceted empty flag: ' + warnings());
    }

    try {
        figure('fr-page', await runtimeView('fr-page'));
        figure('fr-bare', await bareView('fr-bare'));
        figure('fr-bare-row', await bareView('fr-bare-row'));
        const spec = JSON.parse(document.getElementById('fr-runtime-spec').textContent);
        check(spec.data.values.filter(r => r.__src === '_s3' && !('region' in r)).length === 1,
            'fr-runtime: the lowered spec should hold its reference row without a panel');
        await AoV.embed('fr-runtime', spec);
        figure('fr-runtime', await runtimeView('fr-runtime'));
        // The extra panel had no ribbon rows, so Vega warned of its empty extents.
        const infinite = (window.AOV_WARNINGS || []).filter(w => w.indexOf('Infinite extent') !== -1);
        check(infinite.length === 0, 'Vega warned: ' + infinite.join(' | '));
        await sparseLayers();
    } catch (error) {
        failures.push(error.stack || String(error));
    }
    const result = document.createElement('pre');
    result.id = 'aov-facet-reference-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.append(result);
    document.title = failures.length ? 'FAIL' : 'PASS';
})();
