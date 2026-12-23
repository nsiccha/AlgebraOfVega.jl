// Where the label of a horizontal reference (HLines, HSpan) stands in each panel:
// at the right end of the panel's plot area, on its line, also after the panels
// change their width in place.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks += 1; if (!ok) failures.push(message); };
    const pause = () => new Promise(r => setTimeout(r, 20));
    const near = (a, b) => Math.abs(a - b) < 0.51;
    window.addEventListener('error', e => failures.push('error: ' + e.message));
    // Each label with the width of its panel and the reference it names.
    const labels = view => {
        const got = [];
        (function walk(it) {
            if (it.mark && it.mark.marktype === 'text' && it.text === 'LLOQ') got.push(it);
            (it.items || []).forEach(walk);
        })(view.scenegraph().root);
        return got.map(it => {
            const panel = it.mark.group;
            const marks = panel.items.flatMap(m => m.role === 'mark' ? m.items : []);
            const ref = marks.find(m => (m.mark.marktype === 'rule' || m.mark.marktype === 'rect') &&
                m.datum.k === it.datum.k);
            return {x: it.x, x1: it.bounds.x1, x2: it.bounds.x2, width: panel.width, ref: ref && ref.bounds};
        });
    };
    const checkLabels = (name, got) => got.forEach((l, i) => {
        const at = name + ' label ' + i + ' ' + JSON.stringify(l) + ': ';
        check(l.width > 50 && near(l.x, l.width), at + "stands at its panel's right end");
        check(l.x1 > 0 && l.x2 <= l.width, at + "lies inside its panel's plot area");
        check(l.ref && near(l.ref.x2, l.width), at + 'ends where its reference ends');
    });
    const expected = {stack: 4};
    try {
        for (const id of window.AOV_REF_FIGURES) {
            for (let i = 0; i < 300 && !(AoV.views[id] && !AoV._inFlight[id]); i++) await pause();
            for (let i = 0; i < 10; i++) await pause();
            const view = AoV.views[id], got = labels(view);
            check(got.length === (expected[id] || 2), id + ' draws ' + got.length + ' labels');
            checkLabels(id, got);
            // A facet's panels share `child_width`, which the page sets as the frame changes.
            if (!('child_width' in view.getState({signals: n => n === 'child_width'}).signals)) continue;
            await view.signal('child_width', 160).runAsync();
            const narrow = labels(view);
            check(narrow.length > 0 && narrow.every(l => near(l.width, 160)), id + ' panels are 160 px wide');
            checkLabels(id + ' at 160 px', narrow);
        }
    } catch (e) { failures.push('driver: ' + String(e && e.stack || e)); }
    const pre = document.createElement('pre');
    pre.id = 'aov-ref-facet-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
