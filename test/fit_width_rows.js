// A one-layer plot split only into rows fits its frame as the same rows do with
// two layers, and as the plot does without its rows. Its panels' width is the
// view's `child_width` signal: the plain `width` signal, which every Vega view
// has, moves nothing there, so a shrink through it gained nothing and the plot
// took its width back (snag single-layer-row-c1ef2036).
(async function () {
    const failures = [], samples = {};
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
    async function settled(id, previous) {
        for (let i = 0; i < 300; i++) {
            const view = AoV.views[id];
            if (view && view !== previous && !AoV._inFlight[id]) { await pause(600); return AoV.views[id]; }
            await pause(10);
        }
        throw new Error(id + ': embed did not complete');
    }
    const drawn = id => document.querySelector('#' + id + ' canvas').clientWidth;
    // The drawing fills the frame to within the few px a shrink cannot gain 1:1.
    function fits(id, frame, signal) {
        const info = AoV._computedWidths[id] || {}, corr = (AoV._corrections || {})[id] || {}, width = drawn(id);
        samples[id + '@' + frame] = {kind: info.kind, width: info.width, drawn: width, stuck: !!corr.stuck};
        const at = id + ' in ' + frame + 'px: ' + JSON.stringify(samples[id + '@' + frame]);
        check(width <= frame, at + ' runs past its frame');
        check(width > frame - 12, at + ' does not fill its frame');
        check(!corr.stuck, at + ' gave its width back');
        check(AoV.views[id].signal(signal) === info.width, at + ' has ' + signal + ' ' + AoV.views[id].signal(signal));
        return info.width;
    }
    const plots = {'fr-row': 'child_width', 'fr-row-color': 'child_width', 'fr-layers': 'child_width', 'fr-single': 'width'};
    try {
        for (const id of Object.keys(plots)) await settled(id);
        for (const frame of [607, 420, 760]) {
            if (frame !== 607) {
                for (const id of Object.keys(plots)) {
                    const before = AoV.views[id];
                    document.getElementById('wrap-' + id).style.width = frame + 'px';
                    check(AoV._resizeReembed(id) === true, id + ' declined to re-embed at ' + frame + 'px');
                    await settled(id, before);
                }
            }
            const widths = {};
            for (const id of Object.keys(plots)) widths[id] = fits(id, frame, plots[id]);
            check(Math.abs(widths['fr-row'] - widths['fr-layers']) <= 4,
                'at ' + frame + 'px one layer has ' + widths['fr-row'] + 'px panels, two have ' + widths['fr-layers']);
        }
    } catch (error) {
        failures.push(error.stack || String(error));
    }
    const result = document.createElement('pre');
    result.id = 'aov-fit-width-rows-results';
    result.textContent = JSON.stringify({checks, failures, samples});
    document.body.append(result);
    document.title = failures.length ? 'FAIL' : 'PASS';
})();
