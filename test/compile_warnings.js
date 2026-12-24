// The warnings the shipped Vega-Lite compiler logs for each spec, as one list per spec.
const fs = require('fs');
const vm = require('vm');
const path = require('path');
const ctx = vm.createContext({console, structuredClone, setTimeout, clearTimeout});
for (const name of ['vega.min.js', 'vega-lite.min.js']) {
    vm.runInContext(fs.readFileSync(path.join(process.argv[2], name), 'utf8'), ctx);
}
const warnings = JSON.parse(fs.readFileSync(process.argv[3], 'utf8')).map(spec => {
    const lines = [];
    const logger = {level() { return this; }, error(...a) { throw Error(a.join(' ')); },
        warn(...a) { lines.push(a.join(' ')); return this; }, info() { return this; }, debug() { return this; }};
    ctx.vegaLite.compile(spec, {logger});
    return lines;
});
process.stdout.write(JSON.stringify(warnings));
