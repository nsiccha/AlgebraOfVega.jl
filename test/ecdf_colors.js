// The colours an ECDF's jumps (rules), curves (lines) and legend symbols are
// painted in: compiled as the server wrote the spec, and with the config the
// runtime adds on a dark page.
const fs = require('fs');
const vm = require('vm');
const path = require('path');
const ctx = vm.createContext({console, structuredClone, setTimeout, clearTimeout,
    document: {addEventListener() {}, querySelectorAll() { return []; }, readyState: 'complete',
        createElement() { return {style: {}, remove() {}}; }},
    getComputedStyle: () => ({color: 'rgb(221, 221, 221)', backgroundColor: 'rgb(19, 23, 31)', getPropertyValue: () => ''})});
ctx.window = ctx;
for (const name of ['vega.min.js', 'vega-lite.min.js', 'aov-runtime.js']) {
    vm.runInContext(fs.readFileSync(path.join(process.argv[2], name), 'utf8'), ctx);
}
const page = {nodeType: 1, appendChild() {}};

async function painted(spec, config) {
    const view = new ctx.vega.View(ctx.vega.parse(ctx.vegaLite.compile(spec, {config}).spec), {renderer: 'none'});
    try {
        await view.runAsync();
        const found = {rule: new Set(), line: new Set(), legend: new Set()};
        (function walk(item) {
            const mark = item.mark;
            if (mark?.role === 'mark' && found[mark.marktype]) found[mark.marktype].add(item.stroke);
            if (mark?.role === 'legend-symbol') found.legend.add(item.stroke);
            (item.items || []).forEach(walk);
        })(view.scenegraph().root);
        return Object.fromEntries(Object.entries(found).map(([kind, colors]) => [kind, [...colors]]));
    } finally {
        view.finalize();
    }
}

(async () => {
    const results = [];
    for (const spec of JSON.parse(fs.readFileSync(process.argv[3], 'utf8'))) {
        const light = await painted(structuredClone(spec));
        const theme = ctx.AoV.hostThemeConfig(page);
        ctx.AoV._hostInk(spec, theme, page, spec.config);
        results.push({light, dark: await painted(spec, theme)});
    }
    process.stdout.write(JSON.stringify(results));
})().catch(error => { console.error(error); process.exitCode = 1; });
