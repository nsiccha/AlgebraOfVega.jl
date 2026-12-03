(async function () {
    let checks = 0;
    const failures = [], errors = [];
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    window.addEventListener('error', e => errors.push(e.message));
    const pause = () => new Promise(resolve => setTimeout(resolve, 25));
    const ready = id => AoV.views[id] && !AoV._inFlight[id];
    async function until(fn, label) {
        for (let i = 0; i < 400; i++) { if (fn()) return; await pause(); }
        throw new Error('timeout: ' + label);
    }
    function marks(id, type = 'symbol') {
        const out = [];
        (function walk(n) {
            if (n.mark && n.mark.role === 'mark' && n.mark.marktype === type) out.push(n);
            (n.items || []).forEach(walk);
        })(AoV.views[id].scenegraph().root);
        return out;
    }
    const sorted = values => values.slice().sort().join('|');
    const expected = rows => sorted(rows.map(r => [r.a, r.b].map(x => x == null ? '' : String(x)).join(' / ')));
    function verify(id, rows, channel, stage) {
        const drawn = marks(id), field = '__aov_' + channel;
        check(drawn.length === rows.length, stage + ': all points drawn');
        check(sorted(drawn.map(n => n.datum[field])) === expected(rows), stage + ': live combinations');
        check(sorted(drawn.map(n => n.datum.y)) === sorted(rows.map(r => r.y)), stage + ': current values');
        check(drawn.every(n => Number.isFinite(n.x) && Number.isFinite(n.y)), stage + ': finite positions');
        if (channel === 'color') check(new Set(drawn.map(n => n.fill)).size === new Set(rows.map(r => expected([r]))).size,
            stage + ': distinct category colours');
    }
    async function select(id, channel, fields) {
        const control = document.getElementById('aov-remap-' + channel + '-' + id), old = AoV.views[id];
        Array.from(control.options).forEach(o => { o.selected = fields.includes(o.value); });
        control.dispatchEvent(new Event('change', {bubbles: true}));
        await until(() => ready(id) && AoV.views[id] !== old, id + ' remap ' + channel);
    }
    async function changed(id, rows, apply) {
        apply();
        await until(() => ready(id) && sorted(marks(id).map(n => n.datum.y)) === sorted(rows.map(r => r.y)), id + ' data');
    }
    try {
        for (const id of ['control', 'live', 'layered', 'panels', 'cross']) await until(() => ready(id), id);
        const original = JSON.parse(JSON.stringify(AoV.views.control.data('source_0')));
        await select('control', 'color', ['a', 'b']);
        verify('control', original, 'color', 'unchanged positive control');
        let rows = [{x: 1, y: 7, a: 'new-A', b: 'new-C', panel: 'P'},
            {x: 2, y: 8, a: 'new-B', b: 'new-D', panel: 'Q'}];
        for (const id of ['live', 'layered', 'panels']) {
            await changed(id, rows, () => AoV.updateData(id, JSON.parse(JSON.stringify(rows))));
            await select(id, 'color', ['a', 'b']);
            verify(id, rows, 'color', id + ' update then combine');
        }
        rows = [{x: 1, y: 9, a: 'next', b: null}, {x: 2, y: 10, a: 'last', b: 42}];
        await changed('live', rows, () => AoV.updateData('live', JSON.parse(JSON.stringify(rows))));
        verify('live', rows, 'color', 'replace all while combined, null and numeric labels');
        const extra = {x: 3, y: 11, a: 'append', b: 'new'};
        rows = rows.concat(extra);
        await changed('live', rows, () => AoV.appendData('live', [extra]));
        verify('live', rows, 'color', 'append while combined');
        const replacement = {x: 1, y: 12, a: 'replace', b: 'group'};
        rows = rows.filter(r => r.x !== 1).concat(replacement);
        await changed('live', rows, () => AoV.replaceData('live', [replacement], 'x'));
        verify('live', rows, 'color', 'replace one group while combined');
        rows = rows.filter(r => r.x !== 2);
        await changed('live', rows, () => AoV.removeData('live', [2], 'x'));
        verify('live', rows, 'color', 'remove one group while combined');
        await select('live', 'row', ['a', 'b']);
        verify('live', rows, 'row', 'live combined row facets');
        await select('live', 'column', ['a', 'b']);
        verify('live', rows, 'column', 'live combined column facets');
        const refreshed = JSON.parse(JSON.stringify(AoV._origSpecs.live));
        rows = [{x: 4, y: 14, a: 'fresh', b: 'spec'}, {x: 5, y: 15, a: 'other', b: 'spec'}];
        refreshed.data.values = rows;
        await changed('live', rows, () => AoV.updateSpec('live', refreshed));
        verify('live', rows, 'column', 'updated specification retains combination');
        await select('cross', 'row', ['a', 'b']);
        check(marks('cross').length === 4, 'cross-source points keep their combined panels');
        const rules = marks('cross', 'rule');
        check(rules.length === 4, 'cross-source guide is broadcast into all four panels');
        function figureY(n) {
            let y = n.y;
            for (let g = n.mark.group; g; g = g.mark && g.mark.group) y += g.y || 0;
            return y;
        }
        check(new Set(rules.map(figureY)).size === 4, 'broadcast guides occupy four distinct rendered panels');
        check(errors.length === 0, 'no uncaught browser errors: ' + errors.join(' | '));
    } catch (e) { failures.push(String(e.stack || e)); }
    const pre = document.createElement('pre');
    pre.id = 'aov-picker-combos-results'; pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
