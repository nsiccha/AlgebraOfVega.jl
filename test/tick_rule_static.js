// The tick rule a `vsave` file and a bare `to_html(spec)` page run
// (src/tick_rule.jl) against the runtime's (`_tickRulePatch`,
// vendor/aov-runtime.js): for each figure's Vega spec, the runtime patch, the
// bare page's isolated patch and the Julia port must write the same Vega, and
// the counts dropped before the compile must be those the runtime drops
// (`_capTicks`). Then the figure is drawn from the bare page's spec with the
// standalone patch and each labelled axis's tick values are reported, per scale, with
// each compiled axis's count that is not the rule's.
// Usage: node tick_rule_static.js <vendor dir> <fixtures.json>
const fs = require('fs'), vm = require('vm'), path = require('path');
const ctx = vm.createContext({console, structuredClone, setTimeout, clearTimeout,
    document: {addEventListener() {}, querySelectorAll() { return []; }, readyState: 'complete'}});
ctx.window = ctx;
for (const name of ['vega', 'vega-lite', 'aov-runtime'])
    vm.runInContext(fs.readFileSync(path.join(process.argv[2], `${name === 'aov-runtime' ? name : name + '.min'}.js`), 'utf8'), ctx);
// Key order is not part of a Vega spec.
const canon = x => Array.isArray(x) ? x.map(canon) : x && typeof x === 'object' ?
    Object.fromEntries(Object.keys(x).sort().map(k => [k, canon(x[k])])) : x;
const same = (a, b) => JSON.stringify(canon(a)) === JSON.stringify(canon(b));
const ruledAxes = vg => {
    let n = 0;
    (function walk(g) {
        (g.axes || []).forEach(a => { if (a.tickCount && typeof a.tickCount.signal === 'string' && a.tickCount.signal.startsWith('isFinite(')) n++; });
        (g.marks || []).forEach(m => { if (m.type === 'group') walk(m); });
    })(vg);
    return n;
};
(async () => {
    const results = [];
    for (const {name, vl, bare, vg, julia, standalone} of JSON.parse(fs.readFileSync(process.argv[3]))) {
        const runtime = ctx.AoV._tickRulePatch(structuredClone(vg));
        const patch = vm.runInNewContext('(' + standalone + ')');
        const patched = patch(structuredClone(vg));
        const capped = ctx.AoV._capTicks(null, structuredClone(vl));
        // Counts of the compiled axes that are not the rule's, per scale.
        const counts = {};
        (function walk(g) {
            (g.axes || []).forEach(a => { if (!(a.tickCount && typeof a.tickCount.signal === 'string' && a.tickCount.signal.startsWith('isFinite(')))
                (counts[a.scale] = counts[a.scale] || []).push(a.tickCount === undefined ? null : a.tickCount); });
            (g.marks || []).forEach(m => { if (m.type === 'group') walk(m); });
        })(runtime);
        // The bare page: vega-embed compiles its spec and runs the patch.
        const view = new ctx.vega.View(ctx.vega.parse(patch(ctx.vegaLite.compile(bare).spec)), {renderer: 'none'});
        await view.runAsync();
        // A mark's items, or a group item's marks; an axis item's datum names its scale.
        const ticks = {};
        (function walk(node, scale) {
            if (node.marktype !== undefined) {
                if (node.role === 'axis-label') {
                    (ticks[scale] = ticks[scale] || []).push(node.items.map(t => t.datum.value));
                    return;
                }
                (node.items || []).forEach(it => walk(it, node.role === 'axis' && it.datum ? it.datum.scale : scale));
                return;
            }
            (node.items || []).forEach(m => walk(m, scale));
        })(view.scenegraph().root, null);
        view.finalize();
        results.push({name, julia_equal: same(runtime, julia), standalone_equal: same(runtime, patched),
            caps_equal: same(capped.config || {}, bare.config || {}),
            ruled: ruledAxes(runtime), counts, ticks});
    }
    process.stdout.write(JSON.stringify(results));
})();
