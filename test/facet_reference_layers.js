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
    } catch (error) {
        failures.push(error.stack || String(error));
    }
    const result = document.createElement('pre');
    result.id = 'aov-facet-reference-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.append(result);
    document.title = failures.length ? 'FAIL' : 'PASS';
})();
