(async function () {
    const failures = [];
    let checks = 0, embeds = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    const spec = window.AOV_PAGE_CSS.spec;
    const ids = ['pc-clamped', 'pc-plain'];
    const originalEmbed = window.vegaEmbed;
    window.vegaEmbed = function (...args) {
        if (++embeds > 40) throw new Error('fitting did not converge');
        return originalEmbed(...args);
    };
    const settled = id => AoV.views[id] && !AoV._inFlight[id] && !AoV._renderJobs[id];
    async function ready() {
        for (let i = 0; i < 800; i++) {
            if (ids.every(settled)) {
                // A correction re-embed is scheduled after the paint it measures.
                await pause(); await pause();
                if (ids.every(settled)) return;
            }
            await pause();
        }
        throw new Error('plots did not finish embedding');
    }
    // One figure as drawn: the width Vega drew it at (a canvas's style width,
    // an svg's width attribute), the width of its box on the page, where its
    // drawing ends, and its frame.
    function measure(id) {
        const el = document.getElementById(id), view = AoV.views[id];
        const drawing = el.querySelector('canvas.marks,svg.marks');
        const drawn = drawing.tagName === 'CANVAS' ? parseFloat(drawing.style.width) : parseFloat(drawing.getAttribute('width'));
        const frame = el.closest('.aov-plot-area');
        return {drawn, box: drawing.getBoundingClientRect().width,
            right: view.scenegraph().root.bounds.x2 + view.origin()[0], plot: view.width(),
            budget: AoV._computedWidths[id]?.budget, corrected: !!AoV._corrections?.[id],
            scroll: frame.scrollWidth, client: frame.clientWidth};
    }
    try {
        await ready();
        // The rule the clamped column carries does apply to a canvas or svg
        // there (positive control): on anything but the runtime's drawing it
        // is in force.
        const probe = document.createElement('canvas');
        document.querySelector('.clamp').append(probe);
        check(getComputedStyle(probe).maxWidth === '100%', 'the page rule does not reach a canvas in the clamped column');
        probe.remove();
        for (const renderer of ['canvas', 'svg']) {
            for (const width of [455, 337, 150]) {
                embeds = 0;
                document.querySelectorAll('.column').forEach(c => { c.style.width = width + 'px'; });
                await Promise.all(ids.map(id => AoV.embed(id, structuredClone(spec), {renderer, actions: false})));
                await ready();
                const [clamped, plain] = ids.map(measure), label = renderer + '/' + width;
                for (const [name, m] of [['clamped', clamped], ['plain', plain]]) {
                    // Squeezed: a box narrower than the drawing Vega made.
                    check(Math.abs(m.box - m.drawn) <= 0.5, label + '/' + name + ': drawn ' + m.drawn + ' px into a ' + m.box + ' px box');
                    check(m.right <= m.drawn + 0.5, label + '/' + name + ': drawing ends at ' + m.right + ' past ' + m.drawn);
                    if (width === 150) {
                        // Too narrow for the figure: it scrolls in its frame.
                        check(m.scroll > m.client + 2, label + '/' + name + ': no scrolling frame ' + JSON.stringify(m));
                    } else {
                        check(m.drawn <= m.budget, label + '/' + name + ': drawn ' + m.drawn + ' px in a ' + m.budget + ' px frame');
                        check(m.scroll <= m.client, label + '/' + name + ': frame scrolls ' + JSON.stringify(m));
                    }
                }
                // The figure needs the fit's correction at these widths, so
                // the clamped column exercises it (fixture control).
                if (width !== 150) check(plain.corrected, label + ': the fixture needs no fit correction');
                check(clamped.plot === plain.plot && clamped.drawn === plain.drawn,
                    label + ': the page rule changed the figure ' + JSON.stringify({clamped, plain}));
                check(document.documentElement.scrollWidth <= window.innerWidth, label + ': the figure widens the page');
            }
        }
    } catch (error) { failures.push(error.stack || String(error)); }
    finally { window.vegaEmbed = originalEmbed; }
    const result = document.createElement('pre');
    result.id = 'aov-fit-width-page-css-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.append(result);
})();
