(async function () {
    const failures = [];
    let checks = 0, embeds = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    const specs = window.AOV_REMEDY_SPECS, words = window.AOV_REMEDY_TEXTS;
    const column = document.getElementById('remedy-column');
    const originalEmbed = window.vegaEmbed;
    window.vegaEmbed = function (...args) {
        if (++embeds > 20) throw new Error('fitting did not converge');
        return originalEmbed(...args);
    };
    async function ready() {
        for (let i = 0; i < 800; i++) {
            if (AoV.views.remedy && !AoV._inFlight.remedy) {
                // A correction re-embed is scheduled after the paint it measures.
                await pause(); await pause();
                if (!AoV._inFlight.remedy) return;
            }
            await pause();
        }
        throw new Error('plot did not finish embedding');
    }
    function signal(view, names) {
        for (const n of names) { try { const v = view.signal(n); if (typeof v === 'number' && v > 0) return v; } catch (e) {} }
        return null;
    }
    // The figure as drawn: its size against its frame, its plot's, where its
    // legends stand, and which labels it broke onto two lines.
    function measure() {
        const view = AoV.views.remedy, el = document.getElementById('remedy');
        const drawing = el.querySelector('canvas.marks,svg.marks'), frame = el.closest('.aov-plot-area');
        const legends = [], broken = [], texts = [], boxes = [], titles = [], heads = [];
        const pad = view.padding(), left = pad.left + view.origin()[0];
        // Where legends and horizontal axis titles stand, in the drawing's px.
        (function walk(item, x) {
            const m = item.mark;
            if (m && m.role === 'legend') {
                legends.push(item.orient);
                boxes.push({orient: item.orient, x1: x + item.bounds.x1, x2: x + item.bounds.x2});
            }
            if (m && (m.role === 'axis-label' || m.role === 'legend-label') && Array.isArray(item.text)) broken.push(item.text);
            if (m && m.marktype === 'text' && item.text != null) texts.push([].concat(item.text).join(' '));
            // Group titles: a facet's column title (the x title its panels
            // share) and its panels' labels.
            if (m && m.role === 'title-text' && item.text != null)
                heads.push({lines: [].concat(item.text), x1: x + item.bounds.x1, x2: x + item.bounds.x2});
            if (m && m.role === 'axis' && (item.orient === 'bottom' || item.orient === 'top')) {
                for (const t of item.items || []) if (t.role === 'axis-title' && t.items && t.items[0]) {
                    const ti = t.items[0], ax = x + (item.x || 0);
                    titles.push({lines: [].concat(ti.text), x1: ax + ti.bounds.x1, x2: ax + ti.bounds.x2});
                }
            }
            const group = m && m.marktype === 'group';
            (item.items || []).forEach(child => walk(child, x + (group ? item.x || 0 : 0)));
        })(view.scenegraph().root, left);
        const info = AoV._computedWidths.remedy || {};
        return {drawing: drawing.clientWidth, budget: info.budget, computed: info.computed,
            scrolls: frame.scrollWidth > frame.clientWidth + 1, overhang: frame.scrollWidth - frame.clientWidth,
            plot: signal(view, ['child_width', 'width']), plotH: signal(view, ['child_height', 'height']),
            plotLeft: left, padLeft: pad.left, boxes, titles, heads, cols: info.nCols,
            legends, broken, texts, remedies: (AoV._fitRemedies || {}).remedy || {}};
    }
    async function draw(name, renderer, width) {
        embeds = 0;
        column.style.width = width + 'px';
        const spec = structuredClone(specs[name]);
        const before = JSON.stringify(spec);
        await AoV.embed('remedy', spec, {renderer, actions: false});
        await ready();
        check(JSON.stringify(spec) === before, name + ': mutated input');
        return measure();
    }
    async function resize(width) {
        embeds = 0;
        column.style.width = width + 'px';
        check(AoV._resizeReembed('remedy'), 'resize to ' + width + ' not handled');
        await ready();
        return measure();
    }
    const fits = (tag, m) => {
        check(!m.scrolls, tag + ': the frame scrolls by ' + m.overhang + ' px');
        check(m.drawing <= m.budget, tag + ': drawing ' + m.drawing + ' px in a ' + m.budget + ' px frame');
    };
    const none = (tag, m) => check(Object.keys(m.remedies).length === 0, tag + ': a remedy for a figure that fits ' + JSON.stringify(m.remedies));
    // The group title reading `text`, on one line or several.
    const head = (m, text) => m.heads.find(h => h.lines.join(' ') === text) || {lines: [], x1: NaN, x2: NaN};
    // Legends the runtime may move stand beside the plot only while it keeps
    // Vega-Lite's 200 px default width, each panel of a grid included;
    // otherwise they stand above it (decision 172xv1x).
    const besideOnlyWide = (tag, m) => {
        if (m.legends.some(o => o === 'left' || o === 'right'))
            check(m.plot >= 200, tag + ': a ' + m.plot + ' px plot beside its legends');
        else
            check(m.legends.length > 0 && m.legends.every(o => o === 'top') && m.remedies.legendTop,
                tag + ': legends at ' + m.legends + ', layouts ' + JSON.stringify(m.remedies));
    };
    try {
        for (const theme of ['light', 'dark']) {
            document.documentElement.dataset.theme = theme;
            // A host-theme change re-embeds the plot on the page: let it end.
            await pause();
            if (AoV.views.remedy) await ready();
            for (const renderer of (theme === 'light' ? ['canvas', 'svg'] : ['canvas'])) {
                const tag = (s, w) => s + ' ' + w + '/' + renderer + '/' + theme;
                let m;
                // A legend beside the plot moves above it when the figure
                // would otherwise overflow, and the plot takes the frame.
                for (const w of [281, 311]) {
                    m = await draw('side', renderer, w);
                    fits(tag('side', w), m);
                    check(m.legends.length === 1 && m.legends[0] === 'top', tag('side', w) + ': legend at ' + m.legends);
                    check(m.plot >= w - 60, tag('side', w) + ': plot ' + m.plot + ' px');
                    check(m.remedies.legendTop && !m.remedies.breakAt, tag('side', w) + ': remedies ' + JSON.stringify(m.remedies));
                    check(embeds <= 5, tag('side', w) + ': ' + embeds + ' embeds');
                }
                // Where its plot keeps 200 px beside it, it stays: desktop
                // unchanged. Narrower, it moves above although it would fit.
                for (const w of [423, 600, 980]) {
                    m = await draw('side', renderer, w);
                    fits(tag('side', w), m);
                    besideOnlyWide(tag('side', w), m);
                    check(embeds <= 3, tag('side', w) + ': ' + embeds + ' embeds');
                }
                m = await draw('side', renderer, 980);
                check(m.legends[0] === 'right', tag('side', 980) + ': legend at ' + m.legends);
                none(tag('side', 980), m);
                check(embeds <= 2, tag('side', 980) + ': ' + embeds + ' embeds');
                // Three narrow legends would fit beside a plot narrower than
                // 200 px: they move above; with room for 200 px they stay.
                for (const w of [281, 423, 980]) {
                    m = await draw('legends3', renderer, w);
                    fits(tag('legends3', w), m);
                    check(m.legends.length === 3, tag('legends3', w) + ': legends at ' + m.legends);
                    besideOnlyWide(tag('legends3', w), m);
                }
                m = await draw('legends3', renderer, 281);
                check(m.legends.every(o => o === 'top') && m.plot >= 221, tag('legends3', 281) + ': legends at ' + m.legends + ', plot ' + m.plot);
                m = await draw('legends3', renderer, 980);
                check(m.legends.every(o => o === 'right'), tag('legends3', 980) + ': legends at ' + m.legends);
                none(tag('legends3', 980), m);
                // A square plot beside a wide key (Portfolio's Neptune map):
                // it was drawn 121 px wide in a 423 px frame, beside the
                // key, and 330 px wide below it in a 383 px frame.
                for (const w of [383, 423, 483, 533, 633, 980]) {
                    m = await draw('square', renderer, w);
                    fits(tag('square', w), m);
                    besideOnlyWide(tag('square', w), m);
                    check(Math.abs(m.plotH - m.plot) <= 1 && m.plot <= 360, tag('square', w) + ': plot ' + m.plot + 'x' + m.plotH);
                    check(embeds <= 4, tag('square', w) + ': ' + embeds + ' embeds');
                }
                m = await draw('square', renderer, 423);
                check(m.legends[0] === 'top' && m.plot >= 340, tag('square', 423) + ': legend at ' + m.legends + ', plot ' + m.plot);
                m = await draw('square', renderer, 980);
                check(m.legends[0] === 'right' && m.plot === 360, tag('square', 980) + ': legend at ' + m.legends + ', plot ' + m.plot);
                none(tag('square', 980), m);
                // A column grid: each panel keeps 200 px beside the legend.
                for (const w of [423, 633, 980]) {
                    m = await draw('facetlegend', renderer, w);
                    fits(tag('facetlegend', w), m);
                    besideOnlyWide(tag('facetlegend', w), m);
                }
                m = await draw('facetlegend', renderer, 423);
                check(m.legends[0] === 'top', tag('facetlegend', 423) + ': legend at ' + m.legends);
                m = await draw('facetlegend', renderer, 980);
                check(m.legends[0] === 'right', tag('facetlegend', 980) + ': legend at ' + m.legends);
                // A top legend entry wider than the frame breaks its label;
                // before, the plot shrank to 100 px for nothing.
                for (const w of [281, 311]) {
                    m = await draw('toplong', renderer, w);
                    fits(tag('toplong', w), m);
                    check(m.broken.length === 1 && m.broken[0].join(' ') === 'Learned once from the pilot data, then fixed (as in the post)',
                        tag('toplong', w) + ': broken ' + JSON.stringify(m.broken));
                    check(m.plot >= w - 60, tag('toplong', w) + ': plot ' + m.plot + ' px');
                }
                m = await draw('toplong', renderer, 423);
                check(m.broken.length === 0, tag('toplong', 423) + ': broken ' + JSON.stringify(m.broken));
                none(tag('toplong', 423), m);
                // Long category labels beside the plot break at the space
                // nearest their middle; short ones stay on one line.
                m = await draw('categories', renderer, 281);
                fits(tag('categories', 281), m);
                check(m.broken.length === 4 && m.broken.every(l => l.length === 2), tag('categories', 281) + ': broken ' + JSON.stringify(m.broken));
                check(m.broken.some(l => l[0] === 'Lignite, other' && l[1] === 'units included'), tag('categories', 281) + ': split ' + JSON.stringify(m.broken));
                check(m.texts.includes('Wind onshore') && m.texts.includes('Solar'), tag('categories', 281) + ': short labels');
                check(m.plot >= 150, tag('categories', 281) + ': plot ' + m.plot + ' px');
                for (const w of [311, 980]) {
                    m = await draw('categories', renderer, w);
                    fits(tag('categories', w), m);
                    check(m.broken.length === 0, tag('categories', w) + ': broken ' + JSON.stringify(m.broken));
                    none(tag('categories', w), m);
                }
                // An authored legend orient stays; its labels may still break.
                m = await draw('authored', renderer, 281);
                fits(tag('authored', 281), m);
                check(m.legends[0] === 'right', tag('authored', 281) + ': legend at ' + m.legends);
                check(m.broken.length >= 2, tag('authored', 281) + ': broken ' + JSON.stringify(m.broken));
                // Nothing helps: the plot keeps the width it had instead of
                // its 100 px floor, and the frame scrolls by the overhang.
                // Its legend starts at the figure's left edge, so the frame
                // scrolls by less.
                m = await draw('unbreakable', renderer, 281);
                check(m.scrolls, tag('unbreakable', 281) + ': no overhang to scroll');
                check(m.plot === m.computed, tag('unbreakable', 281) + ': plot ' + m.plot + ' px, not ' + m.computed);
                check(m.overhang > 0 && m.overhang < 150, tag('unbreakable', 281) + ': overhang ' + m.overhang);
                check((AoV._corrections || {}).remedy && AoV._corrections.remedy.stuck, tag('unbreakable', 281) + ': not held');
                check(m.boxes[0].x1 < m.plotLeft - 10, tag('unbreakable', 281) + ': legend at ' + JSON.stringify(m.boxes) + ', plot from ' + m.plotLeft);
                check(embeds <= 6, tag('unbreakable', 281) + ': ' + embeds + ' embeds');
                m = await draw('unbreakable', renderer, 423);
                fits(tag('unbreakable', 423), m);
                // A legend below the plot starts at the figure's left edge,
                // under the row names: by AoV's default, and in a spec without
                // it (`…raw`) once it runs past the frame from the plot's left
                // edge. Its labels break only if it still overflows.
                // At 281 px the row names (35 and 36 characters) stay on one
                // line, since labels break only past half the longest
                // breakable label, here a 70-character legend entry: the
                // legend then fits the frame and the row names stick out.
                for (const name of ['legendbelow', 'legendbelowraw']) for (const w of [281, 336, 366]) {
                    m = await draw(name, renderer, w);
                    if (w > 281) fits(tag(name, w), m);
                    const box = m.boxes.find(b => b.orient === 'bottom');
                    check(box && box.x1 <= m.padLeft + 4 && box.x1 >= 0 && box.x2 <= Math.min(m.drawing, m.budget + 2),
                        tag(name, w) + ': legend at ' + JSON.stringify(m.boxes) + ', plot from ' + m.plotLeft +
                        ', drawing ' + m.drawing + ' px in a ' + m.budget + ' px frame');
                    check(!!m.remedies.legendLeft === (name === 'legendbelowraw') && !m.remedies.legendTop,
                        tag(name, w) + ': remedies ' + JSON.stringify(m.remedies));
                    check(words.regimes.every(r => m.texts.includes(r)), tag(name, w) + ': entries ' + JSON.stringify(m.texts));
                    check(m.plot >= 100, tag(name, w) + ': plot ' + m.plot + ' px');
                    check(embeds <= 10, tag(name, w) + ': ' + embeds + ' embeds');
                }
                for (const name of ['legendbelow', 'legendbelowraw']) {
                    m = await draw(name, renderer, 980);
                    fits(tag(name, 980), m);
                    none(tag(name, 980), m);
                    const from = name === 'legendbelow' ? m.padLeft : m.plotLeft;
                    check(Math.abs(m.boxes[0].x1 - from) <= 4, tag(name, 980) + ': legend at ' + JSON.stringify(m.boxes) + ', not from ' + from);
                }
                // A horizontal axis title wider than the frame breaks at its
                // spaces into the fewest lines that fit under the plot, which
                // keeps its width; wider frames keep it on one line.
                for (const w of [281, 336, 366]) {
                    m = await draw('longtitle', renderer, w);
                    fits(tag('longtitle', w), m);
                    const t = m.titles[0] || {lines: []};
                    check(t.lines.length >= 2 && t.lines.length <= 4 && t.lines.join(' ') === words.losstitle,
                        tag('longtitle', w) + ': title ' + JSON.stringify(t.lines));
                    check(t.x1 >= 0 && t.x2 <= m.drawing, tag('longtitle', w) + ': title at ' + t.x1 + '..' + t.x2);
                    check(m.plot >= w - 110, tag('longtitle', w) + ': plot ' + m.plot + ' px');
                    check(m.remedies.titleBreak && !m.remedies.breakAt, tag('longtitle', w) + ': remedies ' + JSON.stringify(m.remedies));
                    check(embeds <= 10, tag('longtitle', w) + ': ' + embeds + ' embeds');
                }
                m = await draw('longtitle', renderer, 980);
                fits(tag('longtitle', 980), m);
                none(tag('longtitle', 980), m);
                check(m.titles[0].lines.length === 1, tag('longtitle', 980) + ': title ' + JSON.stringify(m.titles[0].lines));
                // The same title over a short legend below: the legend ran past
                // the frame only because the title pushed the plot right, so
                // without AoV's default it stays at the plot's edge once the
                // title breaks.
                for (const name of ['titlelegend', 'titlelegendraw']) for (const w of [336, 366]) {
                    m = await draw(name, renderer, w);
                    fits(tag(name, w), m);
                    check(m.remedies.titleBreak && !m.remedies.legendLeft, tag(name, w) + ': remedies ' + JSON.stringify(m.remedies));
                    const box = m.boxes.find(b => b.orient === 'bottom');
                    const from = name === 'titlelegend' ? m.padLeft : m.plotLeft;
                    check(box && Math.abs(box.x1 - from) <= 4, tag(name, w) + ': legend at ' + JSON.stringify(m.boxes) + ', not from ' + from);
                }
                // The x title a row of panels shares, drawn once below them,
                // breaks like an axis title once the panels have reflowed to
                // one column, into lines no wider than the panel; at 311 px
                // the second panel's label, wider than its panel, then breaks
                // at its middle (it fits from about 324 px in this font).
                // Wider frames draw both on one line.
                for (const w of [311, 336, 366, 388]) {
                    m = await draw('shared', renderer, w);
                    fits(tag('shared', w), m);
                    const t = head(m, words.sharedtitle), l = head(m, words.measures[1]);
                    check(t.lines.length === 2 && t.x1 >= 0 && t.x2 <= m.drawing && t.x2 - t.x1 <= m.plot,
                        tag('shared', w) + ': title ' + JSON.stringify(t) + ' under a ' + m.plot + ' px plot');
                    check(m.cols === 1 && m.plot >= m.computed, tag('shared', w) + ': ' + m.cols + ' columns of ' + m.plot + ' px, under ' + m.computed);
                    check(m.remedies.reflow && m.remedies.titleBreak, tag('shared', w) + ': remedies ' + JSON.stringify(m.remedies));
                    check(l.lines.length === (w === 311 ? 2 : 1) && !!m.remedies.breakAt === (w === 311),
                        tag('shared', w) + ': panel label ' + JSON.stringify(l) + ', remedies ' + JSON.stringify(m.remedies));
                    check(head(m, words.measures[0]).lines.length === 1, tag('shared', w) + ': ' + JSON.stringify(m.heads));
                    check(embeds <= 12, tag('shared', w) + ': ' + embeds + ' embeds');
                }
                m = await draw('shared', renderer, 980);
                fits(tag('shared', 980), m);
                none(tag('shared', 980), m);
                check(m.cols === 2 && head(m, words.sharedtitle).lines.length === 1 && head(m, words.measures[1]).lines.length === 1,
                    tag('shared', 980) + ': ' + m.cols + ' columns, ' + JSON.stringify(m.heads));
                // Reflowed into two columns, panels keep the width the
                // frame gives them and the title spans both: two lines.
                m = await draw('shared3', renderer, 600);
                fits(tag('shared3', 600), m);
                {
                    const t = head(m, words.sharedtitle3);
                    check(m.cols === 2 && m.plot >= m.computed, tag('shared3', 600) + ': ' + m.cols + ' columns of ' + m.plot + ' px, under ' + m.computed);
                    check(t.lines.length === 2 && t.x2 - t.x1 > m.plot, tag('shared3', 600) + ': title ' + JSON.stringify(t) + ' over ' + m.plot + ' px panels');
                    check(m.remedies.titleBreak && !m.remedies.breakAt, tag('shared3', 600) + ': remedies ' + JSON.stringify(m.remedies));
                }
                // A figure that fits is drawn as before.
                for (const w of [281, 311, 423, 980]) {
                    m = await draw('fits', renderer, w);
                    fits(tag('fits', w), m);
                    none(tag('fits', w), m);
                    check(m.broken.length === 0 && m.plot === w - 50, tag('fits', w) + ': plot ' + m.plot);
                }
                // One x title under a column grid (src/panel_labels.jl).
                m = await draw('colfacet', renderer, 423);
                check(m.texts.filter(t => t === 'Days after the dose').length === 1, tag('colfacet', 423) + ': x titles ' + JSON.stringify(m.texts));
                check(m.texts.includes('M3: censored'), tag('colfacet', 423) + ': panel labels');
                // An aspect gives the plot its height from its width, within
                // an authored height.
                for (const w of [281, 423, 980]) {
                    m = await draw('aspect', renderer, w);
                    fits(tag('aspect', w), m);
                    check(Math.abs(m.plotH - m.plot) <= 1 && m.plot >= w - 60, tag('aspect', w) + ': plot ' + m.plot + 'x' + m.plotH);
                    m = await draw('aspectcap', renderer, w);
                    check(m.plot === 200 && m.plotH === 200, tag('aspectcap', w) + ': plot ' + m.plot + 'x' + m.plotH);
                    m = await draw('dataaspect', renderer, w);
                    fits(tag('dataaspect', w), m);
                    // y draws 0–5 with its 5% air at the top (0–5.25, the
                    // y range rule), x its 0–10: one unit as long on both.
                    check(Math.abs(m.plotH - m.plot * 5.25 / 10) <= 1, tag('dataaspect', w) + ': plot ' + m.plot + 'x' + m.plotH);
                    m = await draw('fixedaspect', renderer, w);
                    check(m.plot === 240 && m.plotH === 120, tag('fixedaspect', w) + ': plot ' + m.plot + 'x' + m.plotH);
                }
            }
        }
        document.documentElement.dataset.theme = 'light';
        // A resize keeps a layout for narrower frames and tries without it
        // for wider ones.
        let m = await draw('side', 'canvas', 281);
        check(m.legends[0] === 'top', 'resize start: legend at ' + m.legends);
        m = await resize(980);
        check(m.legends[0] === 'right', 'resized 980: legend at ' + m.legends);
        m = await resize(281);
        check(m.legends[0] === 'top' && !m.scrolls, 'resized 281: legend at ' + m.legends);
        check(embeds === 1, 'resized 281: ' + embeds + ' embeds; the layout kept for its budget');
        m = await resize(311);
        check(m.legends[0] === 'top' && !m.scrolls, 'resized 311: legend at ' + m.legends);
        // The same for a key moved above a plot that still fit beside it.
        m = await draw('square', 'canvas', 423);
        check(m.legends[0] === 'top', 'square resize start: legend at ' + m.legends);
        m = await resize(980);
        check(m.legends[0] === 'right' && m.plot === 360, 'square resized 980: legend at ' + m.legends + ', plot ' + m.plot);
        m = await resize(423);
        check(m.legends[0] === 'top' && m.plot >= 340 && !m.scrolls, 'square resized 423: legend at ' + m.legends + ', plot ' + m.plot);
        check(embeds <= 2, 'square resized 423: ' + embeds + ' embeds; the layout kept for its budget');
        // A drawing that grew while its plot narrowed (rows a data change
        // brought in between, as update_spec.jl's plain plot does) is
        // corrected afresh: by its overflow, with no layout change and no
        // held or minimum plot.
        m = await draw('side', 'canvas', 980);
        {
            const info = AoV._computedWidths.remedy, w = info.width;
            info.budget = m.drawing - 20;
            (AoV._correctedRegime = AoV._correctedRegime || {}).remedy = info.regime;
            AoV._corrections.remedy = {regime: info.regime, width: w, wrapRegime: null, cols: info.nCols,
                previousWidth: w + 9, previousRendered: m.drawing - 30};
            let again = null;
            AoV._fitCorrection('remedy', budget => { again = budget; });
            const corr = AoV._corrections.remedy || {};
            check(again !== null && corr.width === w - 20 && !corr.stuck &&
                Object.keys(AoV._fitRemedies.remedy || {}).length === 0,
                'grown drawing: ' + JSON.stringify(corr) + ', layouts ' + JSON.stringify(AoV._fitRemedies.remedy));
        }
        // A new spec forgets the layout.
        m = await draw('side', 'canvas', 980);
        check(m.legends[0] === 'right' && Object.keys(m.remedies).length === 0, 'new spec: ' + JSON.stringify(m.remedies));
    } catch (err) {
        failures.push(String(err && err.stack || err));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-fit-width-remedies-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
