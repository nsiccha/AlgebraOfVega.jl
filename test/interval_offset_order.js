const fs = require('fs'), vm = require('vm'), path = require('path');
const ctx = vm.createContext({console, structuredClone, setTimeout, clearTimeout});
for (const name of ['vega', 'vega-lite'])
    vm.runInContext(fs.readFileSync(path.join(process.argv[2], `${name}.min.js`), 'utf8'), ctx);
function units(s, f) {
    f(s);
    for (const k of ['layer', 'concat', 'hconcat', 'vconcat'])
        for (const c of s[k] || []) units(c, f);
    if (s.spec) units(s.spec, f);
}
function render(spec, median) {
    const warnings = [], logger = {warn: x=>warnings.push(x), error: x=>{throw Error(x);}, info(){}, debug(){}};
    const compiled = ctx.vegaLite.compile(spec, {logger}).spec;
    const view = new ctx.vega.View(ctx.vega.parse(compiled), {renderer:'none', logger}).run();
    const marks = [], labels = new Map();
    function walk(n) {
        const type = n.mark?.marktype;
        if (n.mark?.role === 'axis-label') labels.set(n.datum.value, n);
        if (n.mark?.role === 'mark' && ['symbol','rule'].includes(type) && n.datum?.[median] != null)
            marks.push({type, datum:n.datum, x:n.x, y:n.y, x2:n.x2, y2:n.y2});
        for (const c of n.items || []) walk(c);
    }
    walk(view.scenegraph().root);
    view.finalize();
    return {warnings, marks, labels};
}
const results = [];
for (const {spec, vertical, expected, field, median} of JSON.parse(fs.readFileSync(process.argv[3]))) {
    const {warnings, marks, labels} = render(spec, median);
    const points = marks.filter(m=>m.type === 'symbol'), rules = marks.filter(m=>m.type === 'rule');
    const offset = vertical ? 'x' : 'y', value = vertical ? 'y' : 'x', end = `${value}2`;
    const key = d=>JSON.stringify([d.panel, d.category, d.method, d[median]]);
    const aligned = points.every(p=>rules.filter(r=>key(r.datum) === key(p.datum)).length === 2 &&
        rules.filter(r=>key(r.datum) === key(p.datum)).every(r=>r[offset] === p[offset]));
    const cells = new Map();
    for (const p of points) {
        const k = JSON.stringify([p.datum.panel, p.datum.category]);
        if (!cells.has(k)) cells.set(k, []);
        cells.get(k).push(p);
    }
    const ordered = [...cells.values()].every(ps=> {
        ps.sort((a,b)=>a[offset]-b[offset]);
        return ps.every((p,i)=>Number.isFinite(p[offset]) &&
            (i === 0 || expected.indexOf(ps[i-1].datum[field]) <= expected.indexOf(p.datum[field])));
    });
    const spaced = [...cells.values()].every(ps=> {
        const steps = [];
        for (let i=1; i<ps.length; i++) {
            const ranks = expected.indexOf(ps[i].datum[field]) - expected.indexOf(ps[i-1].datum[field]);
            if (ranks) steps.push((ps[i][offset]-ps[i-1][offset])/ranks);
        }
        return steps.every(x=>x > 0 && Math.abs(x-steps[0]) < 1e-8);
    });
    // The unlinked-axis fixtures have distinct categories in every panel.
    // Vega aligns labels to half pixels, so allow that rounding at the centre.
    const centered = [...cells.values()].every(ps => {
        const label = labels.get(ps[0].datum.category);
        const middle = (ps[0][offset] + ps[ps.length - 1][offset]) / 2;
        return ps.length === expected.length && !!label && Math.abs(middle - label[offset]) <= 0.51;
    });
    // Ordering may move only the categorical coordinate. Compile an ascending
    // control and compare every estimate/bound coordinate and mark count.
    const control = structuredClone(spec);
    units(control, s=> {
        const e = s.encoding?.[`${offset}Offset`];
        if (e) { if (e.scale) delete e.scale.domain; e.sort = 'ascending'; }
    });
    const baseline = render(control, median).marks;
    const values = ms=>ms.map(m=>JSON.stringify([key(m.datum), m.type, m[value], m[end]])).sort();
    results.push({warnings, points:points.length, aligned, ordered, spaced, centered,
        values_unchanged:JSON.stringify(values(marks)) === JSON.stringify(values(baseline))});
}
process.stdout.write(JSON.stringify(results));
