// Check the band positions after the shipped compiler and dataflow have run,
// and exercise SVG output as well as scenegraph generation.
const fs = require('fs');
const vm = require('vm');
const path = require('path');
const ctx = vm.createContext({console, structuredClone, setTimeout, clearTimeout});
for (const name of ['vega.min.js', 'vega-lite.min.js']) {
    vm.runInContext(fs.readFileSync(path.join(process.argv[2], name), 'utf8'), ctx);
}
(async () => {
    const results = [];
    for (const spec of JSON.parse(fs.readFileSync(process.argv[3], 'utf8'))) {
        const view = new ctx.vega.View(ctx.vega.parse(ctx.vegaLite.compile(spec).spec), {renderer: 'none'});
        try {
            await view.runAsync();
            const result = {areas: 0, lines: 0, bounds_match: true};
            const groups = new Set();
            const x = view.scale('x'), y = view.scale('y');
            const same = (a, b) => Number.isFinite(a) && Number.isFinite(b) && Math.abs(a - b) < 1e-8;
            function walk(item) {
                if (item.mark?.role === 'mark' && item.mark.marktype === 'area' && item.datum?.y_lo != null) {
                    result.areas++;
                    groups.add(item.datum.group);
                    result.bounds_match &&= same(item.x, x(item.datum.x)) &&
                        same(item.y, y(item.datum.y_lo)) && same(item.y2, y(item.datum.y_hi));
                }
                if (item.mark?.role === 'mark' && item.mark.marktype === 'line' && item.datum?.y_hat != null) {
                    result.lines++;
                    result.bounds_match &&= same(item.x, x(item.datum.x)) && same(item.y, y(item.datum.y_hat));
                }
                for (const child of item.items || []) walk(child);
            }
            walk(view.scenegraph().root);
            result.groups = [...groups].sort();
            const svg = await view.toSVG();
            result.finite_svg = svg.includes('<path') && !/NaN|Infinity/.test(svg);
            results.push(result);
        } finally {
            view.finalize();
        }
    }
    process.stdout.write(JSON.stringify(results));
})().catch(error => { console.error(error); process.exitCode = 1; });
