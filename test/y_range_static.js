// The y range and x axis line patches a `vsave` file and a bare
// `to_html(spec)` page run (src/y_range.jl, src/singular_domain.jl) against
// the runtime's (`_singularDomainPatch` with its air, `_tickRulePatch`,
// `_zeroLinePatch`, vendor/aov-runtime.js): for each figure's Vega spec, the
// runtime patches, the bare page's isolated patches and the Julia port must
// write the same Vega, and the authored `nice` marked before the compile must
// be the one the runtime marks (`_keptNice`). Then the figure is drawn from
// the bare page's spec with its embed options, and its y domain, y ticks,
// the pixel of y = 0 and the x axis lines that show are reported.
// Usage: node y_range_static.js <vendor dir> <fixtures.json>
const fs = require('fs'), vm = require('vm'), path = require('path');
const ctx = vm.createContext({console, structuredClone, setTimeout, clearTimeout,
    document: {addEventListener() {}, querySelectorAll() { return []; }, readyState: 'complete'}});
ctx.window = ctx;
for (const name of ['vega', 'vega-lite', 'aov-runtime'])
    vm.runInContext(fs.readFileSync(path.join(process.argv[2], `${name === 'aov-runtime' ? name : name + '.min'}.js`), 'utf8'), ctx);
const AoV = ctx.AoV;
// Key order is not part of a spec.
const canon = x => Array.isArray(x) ? x.map(canon) : x && typeof x === 'object' ?
    Object.fromEntries(Object.keys(x).sort().map(k => [k, canon(x[k])])) : x;
const same = (a, b) => JSON.stringify(canon(a)) === JSON.stringify(canon(b));
(async () => {
    const results = [];
    for (const {name, vl, bare, vg, julia, opts} of JSON.parse(fs.readFileSync(process.argv[3]))) {
        // The runtime's order (`_withLiveRows`).
        let runtime = AoV._tickRulePatch(AoV._singularDomainPatch(structuredClone(vg), AoV._yAir(vl)));
        if (AoV._zeroLineOn(vl)) runtime = AoV._zeroLinePatch(runtime);
        const embed = vm.runInNewContext('(' + opts + ')');
        const patched = embed.patch ? embed.patch(structuredClone(vg)) : null;
        // The bare page: vega-embed compiles its spec and runs the patch.
        const view = new ctx.vega.View(ctx.vega.parse(embed.patch(ctx.vegaLite.compile(bare).spec)), {renderer: 'none'});
        await view.runAsync();
        const y = view.scale('y'), ticks = [], lines = [], cells = [];
        (function walk(node, scale, oy) {
            if (node.marktype !== undefined) {
                if (node.role === 'axis-label' && scale === 'y' && !ticks.length) { node.items.forEach(t => ticks.push(t.datum.value)); return; }
                if (node.role === 'axis-domain') {
                    if (scale === 'x') node.items.forEach(it => { if (it.opacity !== 0) lines.push(oy + (it.y || 0)); });
                    return;
                }
                if (node.name === 'cell') node.items.forEach(it => cells.push(oy + (it.y || 0)));
                (node.items || []).forEach(it => walk(it, node.role === 'axis' && it.datum ? it.datum.scale : scale, oy));
                return;
            }
            (node.items || []).forEach(m => walk(m, scale, oy + (node.y || 0)));
        })(view.scenegraph().root, null, 0);
        let height = null;
        for (const s of ['height', 'child_height']) { try { height = view.signal(s); break; } catch (e) { /* not this one */ } }
        results.push({name, julia_equal: same(runtime, julia), standalone_equal: patched !== null && same(runtime, patched),
            nice_equal: same(AoV._keptNice(structuredClone(vl)), bare),
            domain: y.domain(), ticks: ticks.sort((p, q) => p - q), y0: y(0), height, lines, cells});
        view.finalize();
    }
    process.stdout.write(JSON.stringify(results));
})();
