// Compare the marks a page fills in the browser with the same rows at export.
(async function() {
    const {ready, items, sleep} = plotBrowser();
    const failures = [];
    let checks = 0;
    function check(ok, message) { checks++; if (!ok) failures.push(message); }
    const state = id => AoV._ribbonViews[id];
    const buttons = id => document.querySelectorAll('[data-aov-ribbon-view-for="' + id + '"]');
    const marks = (id, type) => items(AoV.views[id], i => i.mark.marktype === type && i.datum && i.datum.med != null);
    const positions = id => marks(id, 'symbol').map(({item, x}) =>
        [item.datum.dose, item.datum.line, item.stroke, x.toFixed(5)].join('/')).sort().join();
    const labels = (id, role) => items(AoV.views[id], i => i.mark.role === role).map(m => m.item.text).join();
    async function settled(id) {
        await sleep();
        return ready(id);
    }
    async function update(id, rows, name = 'bands') {
        AoV.updateData(id, rows.map(row => ({...row})), name);
        return settled(id);
    }
    try {
        for (const {live, rows, score} of window.overlapCases) {
            const result = AoV._ribbonOverlap(live, rows);
            check(result.pairs && Math.abs(result.score - score) <= 0.0005,
                'maximum shared overlap ' + result.score + ', Julia reported ' + score);
        }
        for (const id of ['late', 'known', 'first', 'fixed', 'threshold', 'single']) await ready(id);
        const rows = AoV.views.known.data('bands').map(row => ({...row}));
        const separated = rows.map((r, i) => {
            const m = 10 * Math.floor(i / 5) + 10;
            return {...r, med: m, lo: m-2, q25: m-1, q75: m+1, hi: m+2};
        });
        check(!buttons('late').length && !AoV.setRibbonView('late', 'intervals'), 'no controls before the first x');
        await update('late', rows.slice(0, 5));
        check(buttons('late').length === 2 && state('late').view === 'ribbons', 'one series offers both drawings');
        check(!buttons('late')[0].title && marks('late', 'line').length === 5, 'no pair to compare yet');
        AoV.appendData('late', rows.slice(5), 'bands');
        await settled('late');
        check(state('late').view === 'intervals' && buttons('late')[1].getAttribute('aria-pressed') === 'true',
            'a later overlapping group starts intervals');
        check(state('late').score === state('known').score && state('late').score === 0.476, 'overlap matches Julia');
        check(buttons('late')[0].title && buttons('late')[0].title === buttons('known')[0].title, 'overlap tooltip');
        check(marks('late', 'symbol').length === 15 && marks('late', 'rule').length === 30, 'two bars per median');
        check(positions('late') === positions('known'), 'dose, colour and position match the populated chart');
        check(labels('late', 'axis-label') === labels('known', 'axis-label'), 'log ticks match the populated chart');
        check(labels('late', 'legend-label') === 'B,A,C', 'presorted legend');
        const dose = marks('late', 'symbol').filter(m => m.item.datum.dose === 1).sort((a, b) => a.x - b.x);
        check(dose.map(m => m.item.datum.line).join() === 'B,A,C' && dose[0].x < dose[1].x && dose[1].x < dose[2].x,
            'observed x survives the horizontal spacing');
        await update('first', rows);
        check(positions('first') === positions('known'), 'the drawing exported with one series grows to three');
        await update('late', separated);
        check(state('late').view === 'ribbons' && state('late').score === 0, 'automatic choice moves back to ribbons');
        check(marks('late', 'line').length === 15, 'all three live groups draw as lines');
        buttons('late')[0].click();
        await update('late', rows);
        check(state('late').view === 'ribbons' && state('late').score === 0.476, 'clicking the active drawing pins it');
        buttons('late')[1].click();
        await settled('late');
        await update('late', separated);
        check(state('late').view === 'intervals' && state('late').score === 0, 'interval choice also sticks');
        const ladder = rows.slice(0, 12).map((r, i) => ({...r, dose: i+1}));
        await update('late', ladder);
        check(buttons('late').length === 2 && marks('late', 'symbol').length === 12, 'twelve x values');
        AoV.appendData('late', [{...rows[0], dose: 13, lo: null}], 'bands');
        await settled('late');
        check(!buttons('late').length && !AoV.setRibbonView('late', 'intervals'), 'thirteen x even with missing bounds');
        AoV.removeData('late', [13], 'dose', 'bands');
        await settled('late');
        check(state('late').view === 'intervals' && buttons('late').length === 2, 'choice returns after removal');
        await update('late', []);
        check(!buttons('late').length, 'empty again');
        const wider = separated.map(r => ({...r, dose: r.dose ** 2}));
        await update('late', wider);
        const left = marks('late', 'symbol').find(m => m.item.datum.dose === 1 && m.item.datum.line === 'B');
        check(Math.abs(left.item.datum.__aov_x - 4 ** (-0.7/3)) < 1e-10, 'new logarithmic step after refill');
        await update('threshold', rows);
        check(state('threshold').score === 0.476 && state('threshold').view === 'ribbons', 'compare before rounding');
        await update('fixed', [{dose: 2, value: 3}], 'obs');
        check(!buttons('fixed').length, 'another table cannot enable the switch');
        await update('fixed', separated);
        check(state('fixed').view === 'intervals' && AoV.views.fixed.data('obs').length === 1, 'fixed start keeps observations');
        AoV.replaceData('fixed', separated.slice(0, 5), 'line', 'bands');
        await settled('fixed');
        const last = marks('fixed', 'symbol').find(m => m.item.datum.dose === 1 && m.item.datum.line === 'B');
        check(Math.abs(last.item.datum.__aov_x - (1 + 0.7/3)) < 1e-10, 'linear step follows reordered groups');
        await update('fixed', separated.filter(r => r.dose === 1));
        check(!buttons('fixed').length, 'an observation off the only slot prevents intervals');
        await update('fixed', [{dose: 1, value: 3}], 'obs');
        check(buttons('fixed').length === 2 && marks('fixed', 'symbol').length === 3,
            'the slot drawing returns once all layers fit the ladder');
        AoV.updateData('single', [rows[0]]);
        await settled('single');
        check(marks('single', 'symbol').length === 1 && !buttons('single')[0].title, 'one uncoloured slot');
        AoV.appendData('single', rows.slice(1, 5));
        await settled('single');
        check(marks('single', 'symbol').every(m => m.item.datum.__aov_x === m.item.datum.dose) &&
            marks('single', 'symbol').length === 5, 'uncoloured intervals at the true positions');
    } catch (e) {
        failures.push(String(e.stack || e));
    }
    const out = document.createElement('pre');
    out.id = 'live-ribbon-results';
    out.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(out);
})();
