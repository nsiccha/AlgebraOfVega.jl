// A fitted figure whose axes need less room than the runtime reserves for them
// widens to its frame, in place where a signal holds its width. Should the
// wider drawing overshoot, it goes back, at most to the width that fitted.
(async function () {
    const failures = [];
    let checks = 0, embeds = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
    const column = document.getElementById('fill-column');
    const embed = window.vegaEmbed;
    window.vegaEmbed = function () { embeds++; return embed.apply(this, arguments); };
    async function ready() {
        for (let i = 0; i < 500; i++) {
            if (AoV.views.fill && !AoV._inFlight.fill) {
                await pause(10);
                if (!AoV._inFlight.fill) return;
            }
            await pause(10);
        }
        throw new Error('plot did not finish embedding');
    }
    async function draw(name, renderer, width) {
        embeds = 0;
        column.style.width = width + 'px';
        const spec = structuredClone(window.AOV_FILL[name]);
        await AoV.embed('fill', spec, {renderer, actions: false});
        await ready();
        const drawing = document.querySelector('#fill canvas.marks, #fill svg.marks');
        const info = AoV._computedWidths.fill, frame = drawing.closest('.aov-plot-area');
        const m = {drawn: drawing.clientWidth, budget: info.budget, computed: info.computed, plot: info.width,
            cols: Math.max(1, info.nCols), fits: ((AoV._corrections || {}).fill || {}).fits, embeds};
        const label = name + ' ' + width + '/' + renderer + ' ' + JSON.stringify(m);
        check(m.budget === width, label + ': not sized for its frame');
        check(m.drawn <= m.budget && frame.scrollWidth <= frame.clientWidth, label + ': runs past its frame');
        return Object.assign(m, {label});
    }
    // Full to the px, but for what does not divide among the panels and the
    // 2px the correction leaves alone.
    const full = m => check(m.budget - m.drawn <= Math.max(2, m.cols - 1), m.label + ': leaves ' + (m.budget - m.drawn) + 'px empty');
    try {
        await ready();
        for (const renderer of ['canvas', 'svg']) {
            for (const width of [420, 656, 901]) {
                for (const name of ['reported', 'hidden', 'axes', 'layers', 'single']) {
                    const m = await draw(name, renderer, width);
                    full(m);
                    check(m.plot > m.computed, m.label + ': drew at the first guess, so nothing was tested');
                    if (name === 'reported') check(m.embeds === 2, m.label + ': an aspect needs one more embed for its height');
                    if (name === 'hidden' || name === 'single') check(m.embeds === 1, m.label + ': not widened in place');
                }
            }
            let m = await draw('capped', renderer, 656);
            check(m.plot === 150 && m.embeds === 1, m.label + ': widened past the width its height allows');
            // Wide enough for one more tick label, the widened panels overshoot.
            let back = 0;
            for (let width = 400; width <= 500; width += 4) {
                m = await draw('overhang', renderer, width);
                if (m.fits === undefined) continue;
                check(m.plot >= m.fits, m.label + ': narrower than the width that fitted');
                if (m.plot < m.fits + Math.floor((m.budget - m.drawn) / m.cols)) back++;
            }
            check(back > 0, 'overhang/' + renderer + ': no width overshot, so stepping back was not tested');
        }
    } catch (error) {
        failures.push(error.stack || String(error));
    }
    const result = document.createElement('pre');
    result.id = 'aov-fit-width-fill-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.append(result);
    document.title = failures.length ? 'FAIL' : 'PASS';
})();
