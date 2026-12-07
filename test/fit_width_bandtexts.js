(async function () {
    const failures = [];
    let checks = 0, embeds = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    const specs = window.AOV_BAND_SPECS, rows = window.AOV_BAND_ROWS;
    const column = document.getElementById('band-column');
    const originalEmbed = window.vegaEmbed;
    window.vegaEmbed = function (...args) {
        if (++embeds > 20) throw new Error('fitting did not converge');
        return originalEmbed(...args);
    };
    async function ready() {
        for (let i = 0; i < 800; i++) {
            if (AoV.views.band && !AoV._inFlight.band) {
                // A correction re-embed is scheduled after the paint it measures.
                await pause(); await pause();
                if (!AoV._inFlight.band) return;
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
    // Neighbours of one row of boxes that overlap by more than half a pixel.
    const overlaps = boxes => {
        const out = [];
        boxes.sort((a, b) => a.x1 - b.x1);
        for (let i = 1; i < boxes.length; i++)
            if (boxes[i - 1].x2 > boxes[i].x1 + 0.5) out.push(boxes[i - 1].text + ' x ' + boxes[i].text);
        return out;
    };
    // The figure as drawn: its size against its frame, its x labels (per
    // axis: their angles and overlapping neighbours) and its cell texts (per
    // row of one mark: overlapping neighbours).
    function measure() {
        const view = AoV.views.band, el = document.getElementById('band');
        const drawing = el.querySelector('canvas.marks,svg.marks'), frame = el.closest('.aov-plot-area');
        const axes = [], cellOverlaps = [];
        let cells = 0;
        (function walk(item) {
            const m = item.mark;
            if (m && m.role === 'axis' && (item.orient === 'bottom' || item.orient === 'top')) {
                const labels = [];
                (function collect(n) {
                    if (n.mark && n.mark.role === 'axis-label') { if (shown(n)) labels.push(n); return; }
                    (n.items || []).forEach(collect);
                })(item);
                if (labels.length) axes.push({
                    angles: [...new Set(labels.map(l => ((l.angle || 0) % 360 + 360) % 360))],
                    overlaps: overlaps(labels.map(l => ({x1: l.bounds.x1, x2: l.bounds.x2, text: [].concat(l.text).join(' ')})))});
                return;
            }
            if (item.marktype === 'text' && item.role === 'mark') {
                const rows = {};
                for (const t of item.items || []) {
                    if (!shown(t)) continue;
                    cells++;
                    (rows[Math.round(t.y)] = rows[Math.round(t.y)] || []).push({x1: t.bounds.x1, x2: t.bounds.x2, text: [].concat(t.text).join(' ')});
                }
                Object.values(rows).forEach(r => cellOverlaps.push(...overlaps(r)));
                return;
            }
            (item.items || []).forEach(walk);
        })(view.scenegraph().root);
        const info = AoV._computedWidths.band || {};
        return {drawing: drawing.clientWidth, budget: info.budget, floor: (AoV._bandFloors || {}).band,
            scrolls: frame.scrollWidth > frame.clientWidth + 1, overhang: frame.scrollWidth - frame.clientWidth,
            plot: signal(view, ['child_width', 'width']), axes, cells, cellOverlaps,
            remedies: (AoV._fitRemedies || {}).band || {}};
    }
    async function draw(name, renderer, width) {
        embeds = 0;
        column.style.width = width + 'px';
        const spec = structuredClone(specs[name]);
        const before = JSON.stringify(spec);
        await AoV.embed('band', spec, {renderer, actions: false});
        await ready();
        check(JSON.stringify(spec) === before, name + ': mutated input');
        return measure();
    }
    async function update(rows, name) {
        embeds = 0;
        AoV.updateData('band', structuredClone(rows), name);
        await pause(); await ready(); await pause(); await ready();
        return measure();
    }
    async function resize(width) {
        embeds = 0;
        column.style.width = width + 'px';
        check(AoV._resizeReembed('band'), 'resize to ' + width + ' not handled');
        await ready();
        return measure();
    }
    const fits = (tag, m) => {
        check(!m.scrolls, tag + ': the frame scrolls by ' + m.overhang + ' px');
        check(m.drawing <= m.budget, tag + ': drawing ' + m.drawing + ' px in a ' + m.budget + ' px frame');
    };
    const readable = (tag, m) => {
        check(m.axes.length > 0, tag + ': no x labels');
        m.axes.forEach((a, i) => check(a.overlaps.length === 0, tag + ': axis ' + i + ' labels overlap: ' + a.overlaps.slice(0, 3)));
        check(m.cellOverlaps.length === 0, tag + ': cell texts overlap: ' + m.cellOverlaps.slice(0, 3));
    };
    const angles = (tag, m, want) => m.axes.forEach((a, i) =>
        check(a.angles.length === 1 && a.angles[0] === want, tag + ': axis ' + i + ' labels at ' + a.angles + ', not ' + want));
    const untouched = (tag, m) => {
        check(Object.keys(m.remedies).length === 0, tag + ': layouts for a figure whose texts fit ' + JSON.stringify(m.remedies));
        check(m.floor === undefined, tag + ': readable minimum raised to ' + m.floor);
    };
    try {
        for (const renderer of ['canvas', 'svg']) {
            const tag = (s, w) => s + ' ' + w + '/' + renderer;
            let m;
            // Horizontal labels the author set that would overlap turn
            // upright, and the figure keeps its frame.
            for (const w of [281, 336, 366]) {
                m = await draw('flat', renderer, w);
                readable(tag('flat', w), m);
                angles(tag('flat', w), m, 270);
                fits(tag('flat', w), m);
                check(m.remedies.labelsUpright && m.floor === undefined, tag('flat', w) + ': layouts ' + JSON.stringify(m.remedies) + ', minimum ' + m.floor);
                check(embeds <= 5, tag('flat', w) + ': ' + embeds + ' embeds');
            }
            // Where they fit side by side they stay as written: desktop unchanged.
            m = await draw('flat', renderer, 900);
            readable(tag('flat', 900), m);
            angles(tag('flat', 900), m, 0);
            fits(tag('flat', 900), m);
            untouched(tag('flat', 900), m);
            // A narrower frame turns them upright, a wider one back.
            m = await resize(336);
            readable(tag('flat resized', 336), m);
            angles(tag('flat resized', 336), m, 270);
            fits(tag('flat resized', 336), m);
            m = await resize(900);
            angles(tag('flat resized', 900), m, 0);
            fits(tag('flat resized', 900), m);
            // Labels Vega-Lite turns upright itself are left alone.
            m = await draw('upright', renderer, 336);
            readable(tag('upright', 336), m);
            angles(tag('upright', 336), m, 270);
            untouched(tag('upright', 336), m);
            // Panels of a facet: each panel's labels turn upright, at desktop
            // widths too while they overlap there; an upright line that does
            // not fit its category would widen the panels.
            m = await draw('panels', renderer, 336);
            readable(tag('panels', 336), m);
            angles(tag('panels', 336), m, 270);
            check(m.remedies.labelsUpright, tag('panels', 336) + ': layouts ' + JSON.stringify(m.remedies));
            check(!m.scrolls || m.floor > 100, tag('panels', 336) + ': scrolls by ' + m.overhang + ' px at minimum ' + m.floor);
            check(embeds <= 10, tag('panels', 336) + ': ' + embeds + ' embeds');
            m = await draw('panels', renderer, 900);
            readable(tag('panels', 900), m);
            angles(tag('panels', 900), m, 270);
            fits(tag('panels', 900), m);
            // A heat map's values wider than their columns widen the plot
            // until each fits; the frame scrolls. Its column labels turn
            // upright first.
            for (const w of [336, 366]) {
                m = await draw('heat', renderer, w);
                readable(tag('heat', w), m);
                angles(tag('heat', w), m, 270);
                check(m.cells === 49, tag('heat', w) + ': ' + m.cells + ' cell texts');
                check(m.remedies.labelsUpright && m.floor > 100 && m.plot >= m.floor - 1,
                    tag('heat', w) + ': plot ' + m.plot + ' px, minimum ' + m.floor + ', layouts ' + JSON.stringify(m.remedies));
                check(m.scrolls, tag('heat', w) + ': a ' + m.drawing + ' px figure does not scroll in ' + m.budget + ' px');
                // The usual layouts run before the frame scrolls: the long
                // row names break.
                check(m.remedies.breakAt, tag('heat', w) + ': layouts ' + JSON.stringify(m.remedies));
                check(embeds <= 10, tag('heat', w) + ': ' + embeds + ' embeds');
            }
            const narrow = m.drawing;
            // The minimum stays with the plot; a wide frame draws it wider still.
            m = await resize(960);
            readable(tag('heat resized', 960), m);
            angles(tag('heat resized', 960), m, 0);
            fits(tag('heat resized', 960), m);
            check(m.plot > m.floor, tag('heat resized', 960) + ': plot ' + m.plot + ' px at minimum ' + m.floor);
            m = await resize(366);
            readable(tag('heat resized', 366), m);
            check(m.scrolls && Math.abs(m.drawing - narrow) <= 2, tag('heat resized', 366) + ': ' + m.drawing + ' px, first drawn ' + narrow + ' px');
            // Desktop: the heat map's texts fit, nothing changes.
            m = await draw('heat', renderer, 960);
            readable(tag('heat', 960), m);
            angles(tag('heat', 960), m, 0);
            fits(tag('heat', 960), m);
            untouched(tag('heat', 960), m);
            // Two columns whose values fit: nothing changes.
            m = await draw('heatfits', renderer, 336);
            readable(tag('heatfits', 336), m);
            fits(tag('heatfits', 336), m);
            untouched(tag('heatfits', 336), m);
            // Upright labels of the author's own: only the minimum rises.
            m = await draw('heatupright', renderer, 336);
            readable(tag('heatupright', 336), m);
            angles(tag('heatupright', 336), m, 270);
            check(!m.remedies.labelsUpright && !m.remedies.labelsLevel && m.floor > 100, tag('heatupright', 336) + ': layouts ' + JSON.stringify(m.remedies) + ', minimum ' + m.floor);
            // Labels Vega-Lite stands upright that fit their categories level
            // are drawn level (decision 08nuoo5): groups "1" to "5".
            for (const w of [281, 336, 900]) {
                m = await draw('short', renderer, w);
                readable(tag('short', w), m);
                angles(tag('short', w), m, 0);
                fits(tag('short', w), m);
                check(m.remedies.labelsLevel && !m.remedies.labelsUpright && m.floor === undefined,
                    tag('short', w) + ': layouts ' + JSON.stringify(m.remedies) + ', minimum ' + m.floor);
                check(embeds <= 3, tag('short', w) + ': ' + embeds + ' embeds');
            }
            // An angle of the author's stays.
            m = await draw('shortauthored', renderer, 336);
            angles(tag('shortauthored', 336), m, 270);
            untouched(tag('shortauthored', 336), m);
            // A width of the author's: the page does not size the figure, and
            // measures its labels all the same.
            m = await draw('shortwidth', renderer, 336);
            readable(tag('shortwidth', 336), m);
            angles(tag('shortwidth', 336), m, 0);
            check(embeds <= 3, tag('shortwidth', 336) + ': ' + embeds + ' embeds');
            // Longer labels stay upright where they would not fit level and
            // turn level in a frame with room; a narrower frame stands them
            // up again, a wider one lays them down.
            m = await draw('months', renderer, 336);
            readable(tag('months', 336), m);
            angles(tag('months', 336), m, 270);
            check(!m.remedies.labelsLevel, tag('months', 336) + ': layouts ' + JSON.stringify(m.remedies));
            m = await draw('months', renderer, 900);
            readable(tag('months', 900), m);
            angles(tag('months', 900), m, 0);
            fits(tag('months', 900), m);
            m = await resize(336);
            readable(tag('months resized', 336), m);
            angles(tag('months resized', 336), m, 270);
            fits(tag('months resized', 336), m);
            check(embeds <= 3, tag('months resized', 336) + ': ' + embeds + ' embeds');
            m = await resize(900);
            readable(tag('months resized', 900), m);
            angles(tag('months resized', 900), m, 0);
            fits(tag('months resized', 900), m);
            // Every panel of a facet.
            m = await draw('shortpanels', renderer, 336);
            readable(tag('shortpanels', 336), m);
            angles(tag('shortpanels', 336), m, 0);
            check(m.axes.length === 2, tag('shortpanels', 336) + ': ' + m.axes.length + ' x axes');
            // Rows a page sends later, by name, into tables that start empty
            // (the reporter's figure) are measured once drawn: rows whose
            // labels leave no room stand them up again, shorter ones lay them
            // down again.
            m = await draw('empty', renderer, 336);
            check(m.axes.length === 0, tag('empty', 336) + ': ' + m.axes.length + ' x axes with labels');
            m = await update(rows.fit, 'fit');
            readable(tag('empty + intervals', 336), m);
            angles(tag('empty + intervals', 336), m, 0);
            check(embeds <= 3, tag('empty + intervals', 336) + ': ' + embeds + ' embeds');
            m = await update(rows.short, 'obs');
            readable(tag('empty + counts', 336), m);
            angles(tag('empty + counts', 336), m, 0);
            m = await update(rows.long, 'obs');
            readable(tag('empty + long counts', 336), m);
            angles(tag('empty + long counts', 336), m, 270);
            m = await update(rows.short, 'obs');
            readable(tag('empty + counts again', 336), m);
            angles(tag('empty + counts again', 336), m, 0);
        }
        // A new spec forgets the minimum and the layouts.
        await draw('heat', 'canvas', 336);
        const m = await draw('flat', 'canvas', 900);
        untouched('new spec', m);
    } catch (err) {
        failures.push(String(err && err.stack || err));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-fit-width-bandtexts-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
