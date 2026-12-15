// Renders each dotinterval fixture headless (renderer 'none') and counts, per
// facet panel, the dots (summed `__count` of the binned circles), the median
// points with their estimates, and the interval rules, and checks each median
// stands on its two rules.
// Usage: node dotinterval_facets.js <vendor dir> <fixtures.json>
const fs = require('fs'), vm = require('vm'), path = require('path');
const ctx = vm.createContext({console, structuredClone, setTimeout, clearTimeout});
for (const name of ['vega', 'vega-lite'])
    vm.runInContext(fs.readFileSync(path.join(process.argv[2], `${name}.min.js`), 'utf8'), ctx);

const results = [];
for (const {name, vertical, spec} of JSON.parse(fs.readFileSync(process.argv[3]))) {
    // Node has no window, so the interactive figure's window-bound events
    // (pan/zoom ends) cannot attach here; any other warning is kept.
    const warnings = [], logger = {warn: x => { x = String(x); if (x !== 'Can not resolve event source: window') warnings.push(x); },
                                   error: x => { throw Error(x); }, info() {}, debug() {}};
    const view = new ctx.vega.View(ctx.vega.parse(ctx.vegaLite.compile(spec, {logger}).spec), {renderer: 'none', logger}).run();
    const offset = vertical ? 'x' : 'y', cells = {}, marks = {};
    const cellOf = p => (marks[p] ||= {dots: 0, medians: [], rules: []});
    // A scenegraph mark holds items; a group item holds marks. A facet cell is
    // a group item whose datum names its panel.
    function walkMark(mark, panel) {
        for (const item of mark.items || []) {
            const d = item.datum;
            if (mark.role === 'mark' && mark.marktype !== 'group' && d) {
                const c = cellOf(panel);
                if (mark.marktype === 'symbol' && d.__point__ != null) c.medians.push(item);
                else if (mark.marktype === 'symbol' && d.__count != null) c.dots += d.__count;
                else if (mark.marktype === 'rule') c.rules.push(item);
            } else {
                const p = d && mark.role === 'scope' && 'panel' in d ? d.panel : panel;
                for (const m of item.items || []) walkMark(m, p);
            }
        }
    }
    walkMark(view.scenegraph().root, '-');
    view.finalize();
    const key = d => `${d.category}/${d.method}`;
    for (const [panel, c] of Object.entries(marks)) {
        if (!c.medians.length && !c.dots) continue;
        cells[panel] = {
            dots: c.dots,
            medians: c.medians.map(m => key(m.datum)).sort(),
            rules: c.rules.length,
            estimates: c.medians.filter(m => typeof m.datum.__aov_estimate === 'string' && m.datum.__aov_estimate.length > 0).length,
            aligned: c.medians.every(m => {
                const own = c.rules.filter(r => key(r.datum) === key(m.datum));
                return own.length === 2 && own.every(r => Math.abs(r[offset] - m[offset]) < 1e-9);
            }),
        };
    }
    results.push({name, warnings, cells});
}
process.stdout.write(JSON.stringify(results));
