// usage: node facet_cell_size_draw.js <vendor directory> <specs.json>
// Compiles and draws each spec with the shipped Vega versions and prints, per
// spec, the size of every panel in drawing order, and any error or warning. Node
// has no `window`, which a zoom listens to, so that one warning is expected here.
const fs = require('fs'), vm = require('vm'), path = require('path');
const ctx = vm.createContext({console, structuredClone, setTimeout, clearTimeout});
for (const name of ['vega.min.js', 'vega-lite.min.js']) {
    vm.runInContext(fs.readFileSync(path.join(process.argv[2], name), 'utf8'), ctx);
}

(async () => {
    const results = {};
    for (const [key, spec] of Object.entries(JSON.parse(fs.readFileSync(process.argv[3], 'utf8')))) {
        const errors = [], panels = [], logger = {};
        for (const level of ['level', 'info', 'debug']) logger[level] = () => logger;
        for (const level of ['error', 'warn']) logger[level] = (...text) => {
            const message = text.map(String).join(' ');
            if (message !== 'Can not resolve event source: window') errors.push(message);
            return logger;
        };
        try {
            const vg = ctx.vegaLite.compile(spec, {logger}).spec;
            const view = new ctx.vega.View(ctx.vega.parse(vg), {renderer: 'none', logger});
            await view.runAsync();
            (function walk(item) {
                (item.items || []).forEach(mark => (mark.items || []).forEach(it => {
                    if (mark.marktype !== 'group') return;
                    if (/(^|_)cell$/.test(mark.name || '')) panels.push([it.width, it.height]);
                    walk(it);
                }));
            })(view.scenegraph().root.items[0]);
            view.finalize();
        } catch (e) {
            errors.push(String(e));
        }
        results[key] = {panels, errors};
    }
    console.log(JSON.stringify(results));
})();
