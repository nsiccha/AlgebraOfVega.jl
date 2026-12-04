const fs = require('fs'), vm = require('vm'), path = require('path');
const warnings = [], failures = [];
let checks = 0;
const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
const ctx = vm.createContext({console, structuredClone, setTimeout, clearTimeout});
for (const name of ['vega.min.js', 'vega-lite.min.js']) {
    vm.runInContext(fs.readFileSync(path.join(process.argv[2], name), 'utf8'), ctx);
}
const logger = {level: () => 4, warn: (...args) => warnings.push(args.join(' ')),
    error: (...args) => warnings.push(args.join(' ')), info() {}, debug() {}};
(async () => {
    for (const f of JSON.parse(fs.readFileSync(process.argv[3], 'utf8'))) {
        const label = `${f.kind}/${f.channel}/${f.faceted}`;
        const compiled = ctx.vegaLite.compile(f.spec, {logger}).spec;
        const view = new ctx.vega.View(ctx.vega.parse(compiled), {renderer: 'none', logger});
        try {
            await view.runAsync();
            const labels = [], titles = [], marks = [];
            (function walk(item) {
                if (item.role === 'legend-label') labels.push(...item.items);
                if (item.role === 'legend-title') titles.push(...item.items);
                if (item.mark?.role === 'mark' && item.datum?.id !== undefined &&
                    ['shape', 'rect'].includes(item.mark.marktype)) marks.push(item);
                (item.items || []).forEach(walk);
            })(view.scenegraph().root);
            check(marks.length === f.marks, label + ': every row draws its region');
            check(marks.every(i => Number.isFinite(i.bounds.x1) && Number.isFinite(i.bounds.y1)),
                label + ': finite map positions');
            check(JSON.stringify(labels.map(i => i.datum.value)) === JSON.stringify(f.order),
                label + ': ordered category legend');
            check(JSON.stringify(labels.map(i => String(i.text))) === JSON.stringify(f.order.map(String)),
                label + ': exact category labels');
            check(titles.some(i => i.text === 'Code'), label + ': authored legend title');
            const property = f.channel === 'color' ? 'fill' : 'stroke';
            check(new Set(marks.map(i => i[property])).size === 3, label + ': three categorical colors');
            check(f.order.every(code => new Set(marks.filter(i => i.datum.code === code)
                .map(i => i[property])).size === 1), label + ': shared category colors across panels');
            const svg = await view.toSVG();
            check(svg.includes('Code') && !svg.includes('linearGradient'), label + ': SVG symbol legend');
        } finally { view.finalize(); }
    }
    process.stdout.write(JSON.stringify({checks, failures, warnings}));
})().catch(error => { console.error(error); process.exitCode = 1; });
