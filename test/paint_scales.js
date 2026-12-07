// Paint scale browser checks (snag heatmap-seam-str-266612f1): a heatmap
// beside points coloured by another column strokes each cell in its own
// colour, in layers, panels and a stack, its stroke scale reading the fill
// scale's domain; a re-embed that makes Vega-Lite name the fill's scale
// otherwise still draws every cell so (`_paintTiePatch`); and a picker
// recolour still draws every cell.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    async function ready(id, before) {
        for (let i = 0; i < 400; i++) {
            const view = AoV.views[id];
            if (view && view !== before && !AoV._inFlight[id]) return view;
            await pause();
        }
        throw new Error(id + ': embed did not complete');
    }
    // The heatmap's cells: the stroked data rects.
    function cellsOf(view) {
        const out = [];
        (function walk(node) {
            if (node.marktype === 'rect' && node.role === 'mark')
                (node.items || []).forEach(i => { if (i.stroke) out.push(i); });
            (node.items || []).forEach(walk);
        })(view.scenegraph().root);
        return out;
    }
    function ownColour(id, view) {
        const cells = cellsOf(view);
        check(cells.length === window.AOV_CELLS, id + ': expected ' + window.AOV_CELLS + ' stroked cells, got ' + cells.length);
        const off = cells.filter(c => c.stroke !== c.fill);
        check(off.length === 0, id + ': ' + off.length + ' cells stroked in another colour than their fill, e.g. ' +
            JSON.stringify(off.slice(0, 3).map(c => [c.fill, c.stroke])));
        return cells;
    }
    const units = (node, f) => {
        if (!node || typeof node !== 'object') return;
        if (node.mark) f(node);
        ['layer', 'hconcat', 'vconcat', 'concat'].forEach(k => (node[k] || []).forEach(c => units(c, f)));
        units(node.spec, f);
    };
    try {
        // The fill's scale reads the points' `w` too; the stroke's reads the same domain.
        const layers = await ready('layers');
        ownColour('layers', layers);
        check(JSON.stringify(layers.scale('stroke').domain()) === JSON.stringify(layers.scale('color').domain()),
            'layers: stroke domain ' + JSON.stringify(layers.scale('stroke').domain()) +
            ' is not the fill\'s ' + JSON.stringify(layers.scale('color').domain()));
        check(layers.scale('color').domain()[1] >= 100, 'layers: the fill scale does not read the points\' colour');
        ownColour('panels', await ready('panels'));
        const stacked = await ready('stacked');
        ownColour('stacked', stacked);
        check(JSON.stringify(stacked.scale('stroke').domain()) === JSON.stringify(stacked.scale('concat_0_color').domain()),
            'stacked: stroke domain is not the fill\'s');

        // Points recoloured by a category: Vega-Lite gives each layer a colour
        // scale of its own and names the cells' `layer_0_color`, not the
        // `color` the tie was lowered with.
        const before = AoV.views.renamed;
        const spec = JSON.parse(JSON.stringify(AoV._origSpecs.renamed));
        let recoloured = 0;
        units(spec, u => {
            const c = u.encoding && u.encoding.color;
            if (c && c.field === 'w') { u.encoding.color = {field: 'panel', type: 'nominal'}; recoloured++; }
        });
        check(recoloured === 1, 'renamed: expected one point layer to recolour, found ' + recoloured);
        await AoV._embed('renamed', spec, AoV._embedOpts.renamed, true);
        const renamed = await ready('renamed', before);
        ownColour('renamed', renamed);
        check(JSON.stringify(renamed.scale('stroke').domain()) === JSON.stringify(renamed.scale('layer_0_color').domain()),
            'renamed: stroke domain is not the cells\' fill scale\'s');

        // A picker recolour of every layer: the cells are drawn, each stroked.
        const prior = AoV.views.recoloured;
        AoV.remapEncoding('recoloured', {color: 'panel'});
        const picked = await ready('recoloured', prior);
        const cells = cellsOf(picked);
        check(cells.length === window.AOV_CELLS, 'recoloured: expected ' + window.AOV_CELLS + ' stroked cells, got ' + cells.length);
        check(cells.every(c => /^(#|rgb)/.test(String(c.stroke))), 'recoloured: cells without a stroke colour: ' +
            JSON.stringify(cells.filter(c => !/^(#|rgb)/.test(String(c.stroke))).slice(0, 3).map(c => c.stroke)));
    } catch (e) {
        failures.push(String(e && e.stack || e));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-paint-scales-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
