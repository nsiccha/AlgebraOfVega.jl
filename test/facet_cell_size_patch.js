// Compiles each Vega-Lite spec of a JSON file with the vendored compiler and
// prints, per spec, Vega-Lite's own Vega (`vega`), the runtime's
// `_facetCellSize` of it (`patched`), and the first error each gives when
// drawn (`error`, `patched_error`; null when it draws).
const fs = require('fs'), vm = require('vm'), path = require('path');
const [vendor, specs] = process.argv.slice(2);
const ctx = vm.createContext({console, structuredClone, setTimeout, clearTimeout});
for (const name of ['vega.min.js', 'vega-lite.min.js']) {
    vm.runInContext(fs.readFileSync(path.join(vendor, name), 'utf8'), ctx);
}
const runtime = fs.readFileSync(path.join(vendor, 'aov-runtime.js'), 'utf8');
const source = /\/\* standalone \*\/ _facetCellSize: (function[\s\S]*?\})\s*\/\* end standalone \*\//.exec(runtime)[1];
const patch = vm.runInContext('(' + source + ')', ctx);
const copy = x => JSON.parse(JSON.stringify(x));
async function firstError(vg) {
    const errors = [];
    const logger = {level() { return this; }, error(...a) { errors.push(a.join(' ')); return this; },
        warn() { return this; }, info() { return this; }, debug() { return this; }};
    try {
        await new ctx.vega.View(ctx.vega.parse(vg), {renderer: 'none', logger}).runAsync();
    } catch (e) {
        errors.push(String(e.message));
    }
    return errors.length ? errors[0] : null;
}
(async () => {
    const out = {}, quiet = {level() { return this; }, error() { return this; }, warn() { return this; },
        info() { return this; }, debug() { return this; }};
    for (const [k, spec] of Object.entries(JSON.parse(fs.readFileSync(specs, 'utf8')))) {
        const vega = copy(ctx.vegaLite.compile(spec, {logger: quiet}).spec), patched = copy(patch(copy(vega)));
        out[k] = {vega, patched, error: await firstError(copy(vega)), patched_error: await firstError(copy(patched))};
    }
    process.stdout.write(JSON.stringify(out));
})();
