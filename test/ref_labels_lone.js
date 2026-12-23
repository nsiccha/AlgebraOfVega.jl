// A figure whose only layer is a labelled reference, split into panels A, B and C:
// each panel holds its own line or band and that one's label, and nothing else's.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks += 1; if (!ok) failures.push(message); };
    const pause = () => new Promise(r => setTimeout(r, 20));
    window.addEventListener('error', e => failures.push('error: ' + e.message));
    // The reference marks and labels of each panel, by the group that holds them.
    const panels = view => {
        const got = new Map();
        (function walk(it) {
            const type = it.mark && it.mark.marktype, datum = it.datum || {};
            const label = type === 'text' && /^at /.test(it.text);
            const ref = (type === 'rule' || type === 'rect') && it.mark.role === 'mark' && 'k' in datum;
            if (label || ref) {
                const panel = got.get(it.mark.group) || {refs: [], labels: []};
                panel[label ? 'labels' : 'refs'].push(it);
                got.set(it.mark.group, panel);
            }
            (it.items || []).forEach(walk);
        })(view.scenegraph().root);
        return [...got.entries()].map(([group, p]) => ({group, ...p}));
    };
    try {
        for (const id of window.AOV_REF_FIGURES) {
            for (let i = 0; i < 300 && !(AoV.views[id] && !AoV._inFlight[id]); i++) await pause();
            for (let i = 0; i < 10; i++) await pause();
            const got = panels(AoV.views[id]);
            check(got.length === 3, id + ' draws ' + got.length + ' panels');
            const names = got.flatMap(p => p.refs.map(r => r.datum.k)).sort().join();
            check(names === 'A,B,C', id + ' draws the references ' + names);
            for (const [i, p] of got.entries()) {
                const at = id + ' panel ' + i + ': ';
                check(p.refs.length === 1, at + p.refs.length + ' references');
                check(p.labels.length === 1, at + p.labels.length + ' labels');
                const ref = p.refs[0], label = p.labels[0];
                check(ref && label && label.text === 'at ' + ref.datum.k, at + 'the label names its own reference');
                // A label stands at its line, or at the start of its band: the left
                // edge of a VSpan, the lower one of an HSpan.
                const across = /^h/.test(id), at0 = ref && (across ? ref.y + (ref.height || 0) : ref.x);
                check(ref && label && Math.abs((across ? label.y : label.x) - at0) < 0.51,
                    at + 'the label stands at its reference');
            }
        }
    } catch (e) { failures.push('driver: ' + String(e && e.stack || e)); }
    const pre = document.createElement('pre');
    pre.id = 'aov-ref-lone-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
