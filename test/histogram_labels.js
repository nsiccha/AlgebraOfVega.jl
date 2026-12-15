// Render the emitted specs with the shipped Vega versions. Inspect scenegraph
// axis and legend text and evaluated mark tooltips.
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
            const axis_titles = [], legend_titles = [], legend_labels = [], tooltips = [];
            function walk(item) {
                if (item.mark?.role === 'axis-title') axis_titles.push(item.text);
                if (item.mark?.role === 'legend-title') legend_titles.push(item.text);
                if (item.mark?.role === 'legend-label') legend_labels.push(item.text);
                if (item.mark?.marktype === 'rect' && item.tooltip) tooltips.push(item.tooltip);
                for (const child of item.items || []) walk(child);
            }
            walk(view.scenegraph().root);
            results.push({axis_titles, legend_titles, legend_labels, tooltips});
        } finally {
            view.finalize();
        }
    }
    process.stdout.write(JSON.stringify(results));
})().catch(error => { console.error(error); process.exitCode = 1; });
