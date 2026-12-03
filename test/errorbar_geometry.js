(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const near = (a, b) => Number.isFinite(a) && Math.abs(a - b) < 1e-6;
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    function rules(view) {
        const out = [];
        (function walk(n) {
            if (n.mark && n.mark.marktype === 'rule' && n.mark.role === 'mark') out.push(n);
            for (const child of n.items || []) walk(child);
        })(view.scenegraph().root);
        return out;
    }
    function ends(view, item) {
        const x = view.scale('x'), y = view.scale('y');
        return [[x.invert(item.x), y.invert(item.y)],
            [x.invert(item.x2 == null ? item.x : item.x2), y.invert(item.y2 == null ? item.y : item.y2)]];
    }
    function compare(label, actual, expected) {
        // Vega may reverse a segment, but its two endpoints must be the same.
        const sorted = xs => xs.slice().sort((a,b) => a[0]-b[0] || a[1]-b[1]);
        const a = sorted(actual), b = sorted(expected);
        check(a.length === b.length, label + ': segment count');
        for (let i=0; i<b.length; i++) for (let j=0; j<2; j++)
            check(!!a[i] && near(a[i][j], b[i][j]), label + ': endpoint ' + i + '/' + j + ': ' + JSON.stringify(a[i]) + ' != ' + JSON.stringify(b[i]));
    }
    async function verify(id, expected) {
        const view = AoV.views[id], bars = rules(view);
        compare(id + ' scene', bars.flatMap(item => ends(view, item)), expected);
        check(bars.every(item => near(item.strokeWidth, 3.5)), id + ': line widths');
        const doc = new DOMParser().parseFromString(await view.toSVG(), 'image/svg+xml');
        const lines = [...doc.querySelectorAll('line[aria-roledescription="errorbar"]')];
        check(lines.length === expected.length / 2, id + ': SVG line count');
        const svgEnds = lines.flatMap(line => {
            const pos = (line.getAttribute('transform') || '').match(/translate\(([^,]+),([^\)]+)\)/);
            const x = pos ? +pos[1] : 0, y = pos ? +pos[2] : 0;
            return ends(view, {x, y, x2:x + +(line.getAttribute('x2') || 0), y2:y + +(line.getAttribute('y2') || 0)});
        });
        compare(id + ' SVG', svgEnds, expected);
        check(lines.every(l => +l.getAttribute('stroke-width') === 3.5), id + ': SVG linewidth');
        const ticks = [...doc.querySelectorAll('g.role-mark path')].filter(p => /h8v3\.5h-8Z|h3\.5v8h-3\.5Z/.test(p.getAttribute('d') || ''));
        check(ticks.length === expected.length, id + ': SVG whiskers');
    }
    try {
        for (const [id, c] of Object.entries(ERRORBAR_CASES.cases)) {
            for (let i=0; i<500 && (!AoV.views[id] || AoV._inFlight[id]); i++) await pause();
            check(!!AoV.views[id], id + ': mounted');
            await verify(id, c.expected);
            AoV.updateData(id, ERRORBAR_CASES.rows);
            for (let i=0; i<500; i++) {
                const v = AoV.views[id];
                if (!AoV._inFlight[id] && v && v.data('source_0')[0]?.__aov_error_lower === 93) break;
                await pause();
            }
            await AoV.views[id].runAsync();
            await verify(id + '', c.updated);
            check(AoV.views[id].data('source_0').every((r,i) => r.__aov_error_lower === 93+i && r.low === ERRORBAR_CASES.rows[i].low), id + ': source fields preserved');
        }
    } catch (e) { failures.push(String(e.stack || e)); }
    const pre = document.createElement('pre');
    pre.id = 'aov-errorbar-geometry-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
