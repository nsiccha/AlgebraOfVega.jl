(async function () {
    const failures = [];
    let checks = 0, embeds = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    const specs = window.AOV_LINES_SPECS;
    const column = document.getElementById('lines-column');
    const originalEmbed = window.vegaEmbed;
    window.vegaEmbed = function (...args) {
        if (++embeds > 20) throw new Error('fitting did not converge');
        return originalEmbed(...args);
    };
    async function ready() {
        for (let i = 0; i < 800; i++) {
            if (AoV.views.lines && !AoV._inFlight.lines) {
                // A correction re-embed is scheduled after the paint it measures.
                await pause(); await pause();
                if (!AoV._inFlight.lines) return;
            }
            await pause();
        }
        throw new Error('plot did not finish embedding');
    }
    function signal(view, names) {
        for (const n of names) { try { const v = view.signal(n); if (typeof v === 'number' && v > 0) return v; } catch (e) {} }
        return null;
    }
    const shown = item => item.bounds && item.opacity !== 0 && item.text != null && [].concat(item.text).join('').trim() !== '';
    const name = item => [].concat(item.text).join(' ');
    // The figure as drawn: per left or right axis (one per facet panel), its
    // labels in order down the axis, which of them overlap a neighbour, which
    // are broken onto lines, how far each broken one's centre is from its
    // tick, and the space between a broken label and its neighbours.
    function measure() {
        const view = AoV.views.lines, el = document.getElementById('lines');
        const frame = el.closest('.aov-plot-area');
        const axes = [];
        (function walk(item) {
            const m = item.mark;
            if (m && m.role === 'axis' && (item.orient === 'left' || item.orient === 'right')) {
                const labels = [];
                (function collect(n) {
                    if (n.mark && n.mark.role === 'axis-label') { if (shown(n)) labels.push(n); return; }
                    (n.items || []).forEach(collect);
                })(item);
                labels.sort((a, b) => a.y - b.y);
                const axis = {labels: labels.length, overlaps: [], broken: [], offCentre: [], tight: []};
                labels.forEach((l, i) => {
                    const prev = labels[i - 1], next = labels[i + 1];
                    if (prev && prev.bounds.y2 > l.bounds.y1 + 0.5) axis.overlaps.push(name(prev) + ' x ' + name(l));
                    if (!Array.isArray(l.text)) return;
                    axis.broken.push(l.text.join(' / '));
                    // A label's ink is centred on its tick within a pixel and a half
                    // (one line of 11 px text is drawn 6 px above and 5 px below it).
                    const off = (l.bounds.y1 + l.bounds.y2) / 2 - l.y;
                    if (Math.abs(off) > 1.5) axis.offCentre.push(name(l) + ' ' + off.toFixed(1) + ' px');
                    if (prev && l.bounds.y1 - prev.bounds.y2 < 3.5) axis.tight.push(name(prev) + ' / ' + name(l) + ' ' + (l.bounds.y1 - prev.bounds.y2).toFixed(1) + ' px');
                    if (next && next.bounds.y1 - l.bounds.y2 < 3.5) axis.tight.push(name(l) + ' / ' + name(next) + ' ' + (next.bounds.y1 - l.bounds.y2).toFixed(1) + ' px');
                });
                axes.push(axis);
                return;
            }
            (item.items || []).forEach(walk);
        })(view.scenegraph().root);
        const info = AoV._computedWidths.lines || {};
        return {budget: info.budget, axes, broken: axes.reduce((n, a) => n + a.broken.length, 0),
            height: signal(view, ['child_height', 'height']),
            scrolls: frame.scrollWidth > frame.clientWidth + 1, overhang: frame.scrollWidth - frame.clientWidth,
            remedies: (AoV._fitRemedies || {}).lines || {}};
    }
    async function draw(name, renderer, width) {
        embeds = 0;
        column.style.width = width + 'px';
        const spec = structuredClone(specs[name]);
        const before = JSON.stringify(spec);
        await AoV.embed('lines', spec, {renderer, actions: false});
        await ready();
        check(JSON.stringify(spec) === before, name + ': mutated input');
        return measure();
    }
    async function resize(width) {
        embeds = 0;
        column.style.width = width + 'px';
        check(AoV._resizeReembed('lines'), 'resize to ' + width + ' not handled');
        await ready();
        return measure();
    }
    const readable = (tag, m) => {
        check(m.axes.length > 0, tag + ': no category axis');
        m.axes.forEach((a, i) => {
            check(a.labels > 0, tag + ': axis ' + i + ' has no labels');
            check(a.overlaps.length === 0, tag + ': axis ' + i + ' labels overlap: ' + a.overlaps.slice(0, 3));
            check(a.offCentre.length === 0, tag + ': axis ' + i + ' broken labels off their ticks: ' + a.offCentre.slice(0, 3));
            check(a.tight.length === 0, tag + ': axis ' + i + ' broken labels within 3.5 px of a neighbour: ' + a.tight.slice(0, 3));
        });
    };
    const whole = (tag, m, height) => {
        check(m.broken === 0, tag + ': broken labels at a width where they fit');
        // A layout is kept for its budget and every narrower one.
        const r = m.remedies.breakAt;
        check(!r || m.budget > r.budget, tag + ': label layout at ' + m.budget + ' px ' + JSON.stringify(m.remedies));
        check(m.height === height, tag + ': plot ' + m.height + ' px high, not ' + height);
    };
    try {
        for (const renderer of ['canvas', 'svg']) {
            const tag = (s, w) => s + ' ' + w + '/' + renderer;
            let m;
            // On a phone the long travel region breaks, and the panels grow
            // until it clears its neighbours; the figure still fits its frame.
            for (const w of [336, 360]) {
                m = await draw('mase', renderer, w);
                readable(tag('mase', w), m);
                check(m.axes.length === 2, tag('mase', w) + ': ' + m.axes.length + ' category axes');
                check(m.broken >= 1, tag('mase', w) + ': no label broken');
                check(m.remedies.breakAt && m.remedies.breakAt.tall > 1 && m.height > 230,
                    tag('mase', w) + ': plot ' + m.height + ' px high, layouts ' + JSON.stringify(m.remedies));
                check(!m.scrolls, tag('mase', w) + ': the frame scrolls by ' + m.overhang + ' px');
                // The frame's other layouts take nine embeds before the
                // bands grow (title, legend and labels, and the width).
                check(embeds <= 11, tag('mase', w) + ': ' + embeds + ' embeds');
            }
            const grown = m.height;
            // Desktop: the labels sit on one line, and the panels keep the
            // authored 230 px.
            m = await draw('mase', renderer, 980);
            readable(tag('mase', 980), m);
            whole(tag('mase', 980), m, 230);
            // A narrower frame grows the bands, a wider one gives the plot its
            // authored height back.
            m = await resize(360);
            readable(tag('mase resized', 360), m);
            check(m.broken >= 1 && m.height === grown, tag('mase resized', 360) + ': plot ' + m.height + ' px high, first drawn ' + grown);
            m = await resize(980);
            readable(tag('mase resized', 980), m);
            whole(tag('mase resized', 980), m, 230);
            // Vega-Lite's default 20 px bands also grow for a broken label.
            m = await draw('dots', renderer, 300);
            readable(tag('dots', 300), m);
            check(m.broken >= 1 && m.height > 13 * 20, tag('dots', 300) + ': plot ' + m.height + ' px high, ' + m.broken + ' broken');
            m = await draw('dots', renderer, 1400);
            readable(tag('dots', 1400), m);
            whole(tag('dots', 1400), m, 13 * 20);
            // Bands that already hold two lines keep their height; the broken
            // label is still centred on its tick.
            m = await draw('roomy', renderer, 300);
            readable(tag('roomy', 300), m);
            check(m.broken >= 1 && m.height === 13 * 30 && !(m.remedies.breakAt || {}).tall,
                tag('roomy', 300) + ': plot ' + m.height + ' px high, layouts ' + JSON.stringify(m.remedies));
        }
        // A new spec forgets the taller bands.
        await draw('dots', 'canvas', 300);
        const m = await draw('roomy', 'canvas', 300);
        check(m.height === 13 * 30 && !(m.remedies.breakAt || {}).tall, 'new spec: plot ' + m.height + ' px high, layouts ' + JSON.stringify(m.remedies));
    } catch (err) {
        failures.push(String(err && err.stack || err));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-fit-width-brokenlabels-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
