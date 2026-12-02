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
    for (const [k, f] of JSON.parse(fs.readFileSync(process.argv[3], 'utf8')).entries()) {
        const view = new ctx.vega.View(ctx.vega.parse(ctx.vegaLite.compile(f.spec, {logger}).spec),
            {renderer:'none', logger});
        try {
            await view.runAsync();
            const labels = [], marks = [];
            function walk(item) {
                if (item.role === 'axis-label') labels.push(...item.items);
                if (item.mark?.marktype === 'symbol' && item.datum?.id !== undefined) marks.push(item);
                (item.items || []).forEach(walk);
            }
            walk(view.scenegraph().root);
            check(marks.length === f.marks, k + ': mark count');
            check(marks.every(i => Number.isFinite(i.x) && Number.isFinite(i.y)), k + ': positions');
            for (const [i, value] of f.domain.entries()) {
                check(labels.some(l => l.datum.value === value && l.text === f.labels[i] && l.opacity !== 0),
                    k + ': missing label ' + JSON.stringify([value, f.labels[i]]));
            }
            check(marks.every(i => f.domain.includes(i.datum.id)), k + ': raw identity');
            check(marks.every(i => Object.values(i.tooltip || {}).includes(i.datum.id)), k + ': raw tooltip');
            if (f.domain[0] === 'A') {
                // Two visually identical labels must still occupy separate positions.
                const a = marks.find(i => i.datum.id === 'A'), b = marks.find(i => i.datum.id === 'A  B');
                check(a[f.axis] !== b[f.axis], k + ': duplicate labels merged the marks');
                if (f.axis === 'y') check(f.spec._aov.link.key === 'id', k + ': link key');
            }
            if (f.spec.vconcat) {
                check(labels.some(i => i.text === 'First') && labels.some(i => i.text === 'Second'),
                    k + ': independent panel labels');
            }
        } finally { view.finalize(); }
    }
    process.stdout.write(JSON.stringify({checks, failures, warnings}));
})().catch(error => { console.error(error); process.exitCode = 1; });
