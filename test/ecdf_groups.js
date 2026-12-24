// The curves the shipped compiler and dataflow draw for each spec: every line's
// points in drawing order, any rules, and what the readout lists at the smallest x.
const fs = require('fs');
const vm = require('vm');
const path = require('path');
const ctx = vm.createContext({console, structuredClone, setTimeout, clearTimeout,
    document: {addEventListener() {}, querySelectorAll() { return []; }, readyState: 'complete'}});
ctx.window = ctx;
for (const name of ['vega.min.js', 'vega-lite.min.js', 'aov-runtime.js']) {
    vm.runInContext(fs.readFileSync(path.join(process.argv[2], name), 'utf8'), ctx);
}

(async () => {
    const results = [], AoV = ctx.AoV;
    for (const {spec} of JSON.parse(fs.readFileSync(process.argv[3], 'utf8'))) {
        const view = new ctx.vega.View(ctx.vega.parse(ctx.vegaLite.compile(spec).spec), {renderer: 'none'});
        try {
            await view.runAsync();
            const result = {lines: [], rules: 0, readout: []};
            (function walk(node) {
                if (node.role === 'mark' && node.marktype === 'line' && node.items.length) {
                    result.lines.push(node.items.map(i => ({id: i.datum.id, x: i.datum.x, ecdf: i.datum.__ecdf__, at: [i.x, i.y]})));
                }
                if (node.role === 'mark' && node.marktype === 'rule') result.rules += node.items.length;
                (node.items || []).forEach(walk);
            })(view.scenegraph().root);
            const plan = AoV._readoutPlan(spec);
            for (const scope of AoV._readoutScopes(view, plan)) {
                const items = AoV._readoutItems(plan, scope).filter(i => i.unit.mark === 'line');
                const first = Math.min(...items.map(i => i.value));
                if (items.length) result.readout.push(AoV._readoutEntries(view, plan, items.filter(i => i.value === first))
                    .map(e => ({x: first, value: e.median})));
            }
            results.push(result);
        } finally {
            view.finalize();
        }
    }
    process.stdout.write(JSON.stringify(results));
})().catch(error => { console.error(error); process.exitCode = 1; });
