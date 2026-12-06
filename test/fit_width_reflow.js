// A row of facet panels whose columns are the author's reflows into fewer
// columns only where it would otherwise scroll (snag facet-panels-do-c5e27bab,
// decision 011uy8g); see test/fit_width_reflow.jl.
(async function () {
    const failures = [];
    let checks = 0, embeds = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    const specs = window.AOV_REFLOW_SPECS;
    const column = document.getElementById('reflow-column');
    const originalEmbed = window.vegaEmbed;
    let drawn = null;
    window.vegaEmbed = function (selector, spec, ...rest) {
        if (++embeds > 20) throw new Error('fitting did not converge');
        drawn = spec;
        return originalEmbed(selector, spec, ...rest);
    };
    async function ready() {
        for (let i = 0; i < 800; i++) {
            if (AoV.views.reflow && !AoV._inFlight.reflow) {
                // A correction re-embed is scheduled after the paint it measures.
                await pause(); await pause();
                if (!AoV._inFlight.reflow) return;
            }
            await pause();
        }
        throw new Error('plot did not finish embedding');
    }
    function signal(view, names) {
        for (const n of names) { try { const v = view.signal(n); if (typeof v === 'number' && v > 0) return v; } catch (e) {} }
        return null;
    }
    // The figure as drawn: its width against its frame, its panels (how many,
    // in how many columns and rows, and which of them draw an x axis title),
    // and the spec it was drawn from.
    function measure() {
        const view = AoV.views.reflow, el = document.getElementById('reflow');
        const drawing = el.querySelector('canvas.marks,svg.marks'), frame = el.closest('.aov-plot-area');
        const cells = [], texts = [];
        (function walk(mark, cell) {
            if (mark.marktype === 'group') {
                for (const item of mark.items || []) {
                    let current = cell;
                    // A facet's panels are its `cell` items; a per-panel-Y
                    // wrap's are the groups of its `concat`.
                    if (mark.name === 'cell' || /^concat_\d+_group$/.test(mark.name)) {
                        current = {x: item.x, y: item.y, xTitles: 0};
                        cells.push(current);
                    }
                    for (const child of item.items || []) walk(child, current);
                }
            } else if (mark.marktype === 'text') {
                for (const item of mark.items || []) {
                    if (item.text == null) continue;
                    const text = [].concat(item.text).join(' ');
                    texts.push(text);
                    if (cell && mark.role === 'axis-title' && text === 'Days after the dose') cell.xTitles++;
                }
            }
        })(view.scenegraph().root, null);
        const info = AoV._computedWidths.reflow || {};
        return {drawing: drawing.clientWidth, budget: info.budget, kind: info.kind, nCols: info.nCols,
            frame: frame.clientWidth, scrolls: frame.scrollWidth > frame.clientWidth + 1,
            overhang: frame.scrollWidth - frame.clientWidth, cells: cells.length,
            columns: new Set(cells.map(c => Math.round(c.x))).size, rows: new Set(cells.map(c => Math.round(c.y))).size,
            xTitles: cells.map(c => c.xTitles), plot: signal(view, ['child_width', 'width']), texts,
            remedies: Object.assign({}, (AoV._fitRemedies || {}).reflow), spec: drawn};
    }
    async function draw(name, renderer, width) {
        embeds = 0;
        column.style.width = width + 'px';
        const spec = structuredClone(specs[name]);
        const before = JSON.stringify(spec);
        await AoV.embed('reflow', spec, {renderer, actions: false});
        await ready();
        check(JSON.stringify(spec) === before, name + ': mutated input');
        return measure();
    }
    async function resize(width) {
        embeds = 0;
        column.style.width = width + 'px';
        const again = AoV._resizeReembed('reflow');
        await ready();
        return [again, measure()];
    }
    const fits = (tag, m) => {
        check(!m.scrolls, tag + ': the frame scrolls by ' + m.overhang + ' px');
        check(m.drawing <= m.budget + 2, tag + ': drawing ' + m.drawing + ' px in a ' + m.budget + ' px frame');
    };
    // Drawn as written: no reflow at this width (one kept for a narrower
    // frame stays kept), the authored columns, the spec's own facet.
    const asWritten = (tag, m, columns, rows = 1) => {
        check(!m.remedies.reflow || m.remedies.reflow.budget < m.budget,
            tag + ': reflowed a figure that fits ' + JSON.stringify(m.remedies) + ' at ' + m.budget);
        check(m.columns === columns && m.rows === rows, tag + ': ' + m.columns + ' columns x ' + m.rows + ' rows');
        check(!(m.spec._aov || {}).maxColumns, tag + ': drawn from a reflowed spec');
    };
    // Reflowed: fewer columns than authored, every panel kept, and every
    // panel with its own x axis, as a `layout=` facet draws them.
    const reflowed = (tag, m, panels, most, {columnRow = true, titles = true} = {}) => {
        check(!!m.remedies.reflow, tag + ': no reflow');
        check(m.cells === panels, tag + ': ' + m.cells + ' of ' + panels + ' panels');
        check(m.columns < most && m.columns >= 1, tag + ': ' + m.columns + ' columns (authored ' + most + ')');
        check(m.spec._aov.maxColumns === most && m.spec.columns === m.columns, tag + ': drawn as ' +
            JSON.stringify({columns: m.spec.columns, max: m.spec._aov.maxColumns}));
        if (columnRow) check(m.spec.resolve && m.spec.resolve.axis && m.spec.resolve.axis.x === 'independent', tag + ': x axes not per panel');
        if (titles) check(m.xTitles.every(n => n === 1), tag + ': x titles per panel ' + JSON.stringify(m.xTitles));
    };
    try {
        for (const theme of ['light', 'dark']) {
            document.documentElement.dataset.theme = theme;
            // A host-theme change re-embeds the plot on the page: let it end.
            await pause();
            if (AoV.views.reflow) await ready();
            for (const renderer of (theme === 'light' ? ['canvas', 'svg'] : ['canvas'])) {
                const tag = (s, w) => s + ' ' + w + '/' + renderer + '/' + theme;
                let m;
                // A `col=` row in a phone frame reflows; each panel draws
                // its x axis. In a desktop column it is drawn as before.
                for (const w of [307, 337, 366]) {
                    m = await draw('col3', renderer, w);
                    fits(tag('col3', w), m);
                    reflowed(tag('col3', w), m, 3, 3);
                    check(m.columns === 1, tag('col3', w) + ': ' + m.columns + ' columns');
                    check(m.plot >= w - 120, tag('col3', w) + ': panels ' + m.plot + ' px wide');
                }
                for (const w of [633, 916]) {
                    m = await draw('col3', renderer, w);
                    fits(tag('col3', w), m);
                    asWritten(tag('col3', w), m, 3);
                    check(m.spec.facet.column && !m.spec.facet.field, tag('col3', w) + ': not a column facet');
                }
                // One x title for all panels stays one, under the reflowed row.
                m = await draw('col3shared', renderer, 337);
                fits(tag('col3shared', 337), m);
                reflowed(tag('col3shared', 337), m, 3, 3, {titles: false});
                check(m.texts.filter(t => t === 'Days after the dose').length === 1, tag('col3shared', 337) + ': x titles ' + JSON.stringify(m.texts));
                check(m.texts.includes('M3: censored'), tag('col3shared', 337) + ': panel labels');
                // Five panels with a legend beside them.
                m = await draw('col5legend', renderer, 366);
                fits(tag('col5legend', 366), m);
                reflowed(tag('col5legend', 366), m, 5, 5);
                m = await draw('col5legend', renderer, 916);
                fits(tag('col5legend', 916), m);
                asWritten(tag('col5legend', 916), m, 5);
                // An authored `layout=` count reflows below it, never above.
                for (const [name, panels, most, wide] of [['wrap2', 4, 2, 916], ['wrap4', 8, 4, 869]]) {
                    m = await draw(name, renderer, 337);
                    fits(tag(name, 337), m);
                    reflowed(tag(name, 337), m, panels, most);
                    m = await draw(name, renderer, wide);
                    fits(tag(name, wide), m);
                    asWritten(tag(name, wide), m, most, panels / most);
                    check(m.spec.columns === most, tag(name, wide) + ': columns ' + m.spec.columns);
                }
                // Wrapped panels with per-panel y scales (a `concat`).
                m = await draw('concat2', renderer, 337);
                fits(tag('concat2', 337), m);
                reflowed(tag('concat2', 337), m, 4, 2, {columnRow: false});
                m = await draw('concat2', renderer, 916);
                fits(tag('concat2', 916), m);
                asWritten(tag('concat2', 916), m, 2, 2);
                // A unit's `encoding.column` reflows as its wrap channel.
                m = await draw('enc3', renderer, 337);
                fits(tag('enc3', 337), m);
                reflowed(tag('enc3', 337), m, 3, 3);
                check(m.spec.encoding.facet && !m.spec.encoding.column, tag('enc3', 337) + ': not a wrap channel');
                m = await draw('enc3', renderer, 916);
                fits(tag('enc3', 916), m);
                asWritten(tag('enc3', 916), m, 3);
                // A grid with rows keeps its grid, and its frame scrolls.
                m = await draw('grid', renderer, 337);
                asWritten(tag('grid', 337), m, 3, 2);
                check(m.scrolls, tag('grid', 337) + ': a 3-column grid fits 337 px');
                // Authored panel widths keep their width: the row is drawn
                // as written where it fits, and gives up columns where not.
                m = await draw('fixed3', renderer, 1400);
                fits(tag('fixed3', 1400), m);
                asWritten(tag('fixed3', 1400), m, 3);
                check(m.kind === 'row' && m.plot === 260, tag('fixed3', 1400) + ': ' + m.kind + ' ' + m.plot);
                m = await draw('fixed3', renderer, 600);
                fits(tag('fixed3', 600), m);
                reflowed(tag('fixed3', 600), m, 3, 3);
                check(m.plot === 260, tag('fixed3', 600) + ': panels ' + m.plot + ' px');
            }
        }
        // Resizing: a narrower frame reflows, a wider one tries the authored
        // row again, and an unchanged one draws nothing new.
        let again, m = await draw('col3', 'canvas', 980);
        asWritten('resize col3 980', m, 3);
        for (const [w, cols] of [[337, 1], [980, 3], [366, 1], [633, 3]]) {
            [again, m] = await resize(w);
            check(again, 'resize col3 to ' + w + ' not handled');
            fits('resize col3 ' + w, m);
            check(m.columns === cols, 'resize col3 ' + w + ': ' + m.columns + ' columns');
            check(embeds <= 4, 'resize col3 ' + w + ': ' + embeds + ' embeds');
        }
        m = await draw('fixed3', 'canvas', 1400);
        const view = AoV.views.reflow;
        [again, m] = await resize(1300);
        check(!again && AoV.views.reflow === view, 'resize fixed3 1300: a row that still fits re-embedded');
        [again, m] = await resize(600);
        check(again, 'resize fixed3 600 not handled');
        fits('resize fixed3 600', m);
        check(m.columns < 3 && m.plot === 260, 'resize fixed3 600: ' + m.columns + ' columns of ' + m.plot);
        [again, m] = await resize(1400);
        check(again, 'resize fixed3 1400 not handled');
        asWritten('resize fixed3 1400', m, 3);
        check(m.kind === 'row', 'resize fixed3 1400: ' + m.kind);
        [again, m] = await resize(1400);
        check(!again, 'resize fixed3 1400 again re-embedded');
    } catch (error) { failures.push(error.stack || String(error)); }
    const result = document.createElement('pre');
    result.id = 'aov-fit-width-reflow-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.append(result);
    document.title = failures.length ? 'FAIL' : 'PASS';
})();
