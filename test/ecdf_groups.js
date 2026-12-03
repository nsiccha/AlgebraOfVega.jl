// Inspect the marks produced by the shipped compiler and dataflow, including
// each line point's empirical cumulative probability.
const fs = require('fs');
const vm = require('vm');
const path = require('path');
const ctx = vm.createContext({console, structuredClone, setTimeout, clearTimeout});
for (const name of ['vega.min.js', 'vega-lite.min.js']) {
    vm.runInContext(fs.readFileSync(path.join(process.argv[2], name), 'utf8'), ctx);
}

(async () => {
    const results = [];
    for (const {spec} of JSON.parse(fs.readFileSync(process.argv[3], 'utf8'))) {
        const view = new ctx.vega.View(ctx.vega.parse(ctx.vegaLite.compile(spec).spec), {renderer: 'none'});
        try {
            await view.runAsync();
            const result = {rule: [], line: [], finite: true};
            function walk(item) {
                const kind = item.mark?.marktype;
                if (item.mark?.role === 'mark' && (kind === 'rule' || kind === 'line') && item.datum?.id != null) {
                    result[kind].push({id: item.datum.id, ecdf: item.datum.__ecdf__});
                    result.finite &&= Number.isFinite(item.x) && Number.isFinite(item.y);
                    if (kind === 'rule') result.finite &&= Number.isFinite(item.y2) && item.y !== item.y2;
                }
                for (const child of item.items || []) walk(child);
            }
            walk(view.scenegraph().root);
            results.push(result);
        } finally {
            view.finalize();
        }
    }
    process.stdout.write(JSON.stringify(results));
})().catch(error => { console.error(error); process.exitCode = 1; });
