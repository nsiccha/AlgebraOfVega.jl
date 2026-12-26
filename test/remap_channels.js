// node remap_channels.js VENDOR FIXTURES : each fixture's spec after the picker's
// remap (`AoV._remappedSpec`), or as authored where `mapping` is null, drawn
// headless by the vendored Vega.
const fs = require('fs'), vm = require('vm'), path = require('path');
const [vendor, input] = process.argv.slice(2);
const noop = () => {};
const element = () => ({addEventListener: noop, querySelectorAll: () => [], appendChild: noop, style: {}, classList: {add: noop}});
const ctx = vm.createContext({console: {log: noop, info: noop, warn: noop, error: noop}, structuredClone, setTimeout, clearTimeout});
ctx.window = ctx; ctx.self = ctx; ctx.addEventListener = ctx.removeEventListener = noop;
ctx.document = {addEventListener: noop, removeEventListener: noop, querySelectorAll: () => [], querySelector: () => null, getElementById: () => null,
    createElement: element, head: element(), body: element(), documentElement: element(), readyState: 'complete'};
ctx.MutationObserver = ctx.ResizeObserver = ctx.IntersectionObserver = class { observe() {} disconnect() {} };
ctx.matchMedia = () => ({matches: false, addEventListener: noop});
ctx.getComputedStyle = () => ({getPropertyValue: () => ''});
ctx.location = {search: '', href: ''}; ctx.navigator = {userAgent: ''};
for (const name of ['vega.min.js', 'vega-lite.min.js', 'aov-runtime.js'])
    vm.runInContext(fs.readFileSync(path.join(vendor, name), 'utf8'), ctx);
(async () => {
    const out = [];
    for (const {spec, mapping} of JSON.parse(fs.readFileSync(input, 'utf8'))) {
        ctx.AoV._origSpecs = {t: spec};
        const s = mapping ? ctx.AoV._remappedSpec('t', mapping) : spec, tooltips = [];
        (function walk(n) {
            if (!n || typeof n !== 'object') return;
            if (n.encoding && Array.isArray(n.encoding.tooltip)) tooltips.push(n.encoding.tooltip.map(t => t.field));
            ['layer', 'hconcat', 'vconcat', 'concat'].forEach(k => (n[k] || []).forEach(walk));
            walk(n.spec);
        })(s);
        const warnings = [], logger = {level() { return this; }, info: noop, debug: noop,
            warn: (...a) => warnings.push(a.join(' ')), error: (...a) => warnings.push(a.join(' '))};
        const view = new ctx.vega.View(ctx.vega.parse(ctx.vegaLite.compile(s, {logger}).spec), {renderer: 'none', logger});
        await view.runAsync();
        const headers = [], legend = [], axisTitles = [];
        let marks = 0;
        const lines = [], paths = [], bands = [];   // the items and course of every line drawn, the items of every area
        (function walk(i) {
            if (i.role === 'mark' && i.marktype === 'line' && i.items.length) {
                lines.push(i.items.length);
                paths.push([i.items[0], i.items[i.items.length - 1]].map(p => [p.x, p.y].map(Math.round)));
            }
            if (i.role === 'mark' && i.marktype === 'area' && i.items.length) bands.push(i.items.length);
            if (i.role === 'legend-label') legend.push(...i.items.map(t => String(t.text)));
            if (i.marktype === 'group' && i.role === 'scope') marks += i.items.filter(g => JSON.stringify((g.items || []).map(m => m.role === 'mark' && m.items.length)).match(/[1-9]/)).length;
            if (i.role === 'title-text' || i.mark && i.mark.role === 'title-text') { if (i.text !== undefined) headers.push(String(i.text)); }
            if (i.mark && i.mark.role === 'axis-title' && i.text) axisTitles.push(String(i.text));
            (i.items || []).forEach(walk);
        })(view.scenegraph().root);
        view.finalize();
        out.push({facet: s.facet || null, columns: s.columns === undefined ? null : s.columns,
            scales: s.resolve?.scale || {}, tooltips, headers, axisTitles, legend, marks, lines, paths, bands, warnings});
    }
    process.stdout.write(JSON.stringify(out));
})().catch(error => { process.stderr.write(String(error && error.stack || error)); process.exitCode = 1; });
