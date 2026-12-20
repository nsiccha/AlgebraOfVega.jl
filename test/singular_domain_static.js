// The single-value domain patch a `vsave` file and a bare `to_html(spec)` page
// run (src/singular_domain.jl) against the runtime's (`_singularDomainPatch`):
// for each figure's Vega spec, the runtime patch, the bare page's isolated
// patch and the Julia port must write the same Vega; then the figure is drawn
// with the bare page's embed options and its scale domains are reported.
// Usage: node singular_domain_static.js <vendor dir> <fixtures.json>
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
const results = [];
for (const {name, vl, vg, julia, opts} of JSON.parse(fs.readFileSync(process.argv[3]))) {
    // The bare page runs the tick rule after it (src/tick_rule.jl), and the
    // figure's y air and x axis line (src/y_range.jl), as the runtime does.
    let runtime = ctx.AoV._tickRulePatch(ctx.AoV._singularDomainPatch(structuredClone(vg), ctx.AoV._yAir(vl)));
    if (ctx.AoV._zeroLineOn(vl)) runtime = ctx.AoV._zeroLinePatch(runtime);
    const embed = vm.runInNewContext('(' + opts + ')');
    const patched = embed.patch ? embed.patch(structuredClone(vg)) : null;
    const widened = JSON.stringify(runtime).includes('_aov_natural');
    // The bare page: vega-embed compiles the figure and runs its patch.
    const patch = embed.patch || (x => x);
    const view = new ctx.vega.View(ctx.vega.parse(patch(ctx.vegaLite.compile(vl).spec)), {renderer: 'none'}).run();
    const domains = {};
    for (const s of ['x', 'y', 'color', 'fill']) { try { domains[s] = view.scale(s).domain(); } catch (e) {} }
    view.finalize();
    results.push({name, widened, julia_equal: same(runtime, julia), standalone_equal: patched !== null && same(runtime, patched), domains});
}
process.stdout.write(JSON.stringify(results));
