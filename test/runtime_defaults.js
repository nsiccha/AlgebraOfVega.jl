const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const [vendor, input] = process.argv.slice(2);
const context = vm.createContext({console, structuredClone, setTimeout, clearTimeout});
for (const name of ['vega.min.js', 'vega-lite.min.js']) {
    vm.runInContext(fs.readFileSync(path.join(vendor, name), 'utf8'), context);
}
(async () => {
    for (const {spec, width, height} of JSON.parse(fs.readFileSync(input, 'utf8'))) {
        const compiled = context.vegaLite.compile(spec).spec;
        const view = new context.vega.View(context.vega.parse(compiled), {renderer: 'none'});
        try {
            await view.runAsync();
            assert.equal(view.width(), width);
            assert.equal(view.height(), height);
            assert.match(await view.toSVG(), /<svg/);
        } finally {
            view.finalize();
        }
    }
})().catch(error => { console.error(error); process.exitCode = 1; });
