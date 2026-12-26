// Browser interactions shared by the row, wrap and axis title fixtures.
async function checkPanels(run) {
    const failures = [], samples = {};
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const {sleep, ready, items, surface, pointerAt: move, leave, box} = plotBrowser();
    const pointerAt = (id, at) => move(id, at.x, at.y);
    const axisTitles = view => items(view, it => it.mark.role === 'axis-title').map(t => t.item.text).filter(Boolean);
    async function shownCells() {
        for (let i = 0; i < 50; i++) {
            const el = document.getElementById('vg-tooltip-element');
            if (el && el.classList.contains('visible'))
                return [...document.querySelectorAll('#vg-tooltip-element td, #vg-tooltip-element th')].map(e => e.textContent);
            await sleep(10);
        }
        return null;
    }
    // The y scale type of each panel, in display order.
    function yTypes(view) {
        const out = [];
        for (let k = 0; ; k++) {
            let s = null;
            try { s = view.scale('concat_' + k + '_y'); } catch (e) { /* no such panel */ }
            if (!s) break;
            out.push(s.type);
        }
        return out;
    }
    const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

    // The row and wrap fixtures draw the same scales and interval tooltips.
    // They differ in layout, readout scope and when resizing has settled.
    function checkAxes(id, view, expected) {
        const types = yTypes(view);
        samples[id + ' y types'] = types;
        check(same(types, expected), id + ': y scale types ' + JSON.stringify(types));
        let x = null;
        try { x = view.scale('x'); } catch (e) { /* none */ }
        check(!!x && x.type === 'log', id + ': no shared log x scale');
        const titles = axisTitles(view);
        samples[id + ' axis titles'] = titles;
        check(window.AOV_PANELS.every(p => titles.includes(p)), id + ': axis titles ' + JSON.stringify(titles));
        check(!titles.includes('Exposure'), id + ': an axis still reads the mapping title');
        return titles;
    }
    async function checkMedians(id, view) {
        for (const p of window.AOV_PANELS) {
            const pt = items(view, it => it.mark.role === 'mark' && it.mark.marktype === 'symbol' &&
                it.datum && it.datum.panel === p && +it.datum.dose === 80 && it.datum.__aov_estimate !== undefined)[0];
            check(!!pt, 'intervals drawing: no median point at 80 mg in ' + p);
            if (!pt) continue;
            pointerAt(id, pt);
            const shown = await shownCells();
            samples['tooltip ' + p] = shown;
            check(!!shown && shown.some(c => c === p + ': median (95% interval)'), p + ': tooltip ' + JSON.stringify(shown));
            leave(id);
            await sleep(30);
        }
    }

    try {
        await run({samples, check, sleep, ready, items, axisTitles, surface, pointerAt,
            leave, shownCells, box, yTypes, same, checkAxes, checkMedians});
        if (window.AOV_LOG) {
            samples.errors = window.AOV_ERRORS.slice();
            check(!samples.errors.length, 'console errors or warnings: ' + JSON.stringify(samples.errors));
        }
    } catch (e) {
        failures.push(String(e && e.stack || e));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-panel-results';
    pre.textContent = JSON.stringify({checks, failures, samples});
    document.body.appendChild(pre);
}
