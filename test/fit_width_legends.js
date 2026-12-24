(async function () {
    const failures = [];
    let checks = 0, embeds = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    const fixture = window.AOV_LEGENDS;
    const column = document.getElementById('legend-column');
    const originalEmbed = window.vegaEmbed;
    window.vegaEmbed = function (...args) {
        if (++embeds > 20) throw new Error('fitting did not converge');
        return originalEmbed(...args);
    };
    async function ready() {
        for (let i = 0; i < 500; i++) {
            if (AoV.views.legends && !AoV._inFlight.legends) {
                // A correction re-embed is scheduled after the paint it measures.
                await pause();
                if (!AoV._inFlight.legends) return;
            }
            await pause();
        }
        throw new Error('plot did not finish embedding');
    }
    // The legend's labels as drawn, in drawing px; checks that the whole
    // figure, legend included, lies inside the column it was sized for.
    function measure(label, labels) {
        const view = AoV.views.legends;
        const el = document.getElementById('legends');
        const drawing = el.querySelector('canvas.marks,svg.marks');
        const budget = AoV._computedWidths.legends.budget;
        const texts = [];
        (function walk(item, x, y) {
            if (item.mark?.marktype === 'text' && item.mark.role === 'legend-label') {
                const b = item.bounds;
                texts.push({text: String(item.text), x1: x + b.x1, x2: x + b.x2, y: Math.round(y + b.y1)});
            }
            const group = item.mark?.marktype === 'group';
            for (const child of item.items || []) walk(child,
                x + (group ? item.x || 0 : 0), y + (group ? item.y || 0 : 0));
        })(view.scenegraph().root, view.origin()[0] + view.padding().left, view.origin()[1] + view.padding().top);
        check(labels.every(g => texts.some(t => t.text === g)), label + ': legend entries missing ' + JSON.stringify(texts.map(t => t.text)));
        check(texts.every(t => t.x1 >= -0.5 && t.x2 <= drawing.clientWidth + 0.5), label + ': legend label outside the drawing');
        check(drawing.clientWidth <= budget, label + ': drawing ' + drawing.clientWidth + ' px in a ' + budget + ' px column');
        const frame = el.closest('.aov-plot-area');
        check(frame.scrollWidth <= frame.clientWidth + 1, label + ': the frame scrolls sideways');
        check(document.documentElement.scrollWidth <= window.innerWidth, label + ': chart widens the page');
        const rows = new Set(texts.map(t => t.y)).size;
        const first = Math.min(...texts.map(t => t.y));
        return {rows, cols: texts.filter(t => t.y === first).length, width: view.width(), budget, drawn: drawing.clientWidth};
    }
    async function draw(name, renderer, width) {
        embeds = 0;
        column.style.width = width + 'px';
        const spec = structuredClone(fixture.specs[name]);
        const before = JSON.stringify(spec);
        await AoV.embed('legends', spec, {renderer, actions:false});
        await ready();
        check(JSON.stringify(spec) === before, name + ': mutated input');
    }
    async function resize(width) {
        embeds = 0;
        column.style.width = width + 'px';
        check(AoV._resizeReembed('legends'), 'resize to ' + width + ' not handled');
        await ready();
    }
    const fits = () => Object.values(AoV._legendFits.legends || {});
    // The map has no axes, so its plot takes the whole column but its padding.
    const fills = (m, column) => m.budget === column && m.drawn >= column - 2 && m.width >= column - 30;
    try {
        for (const renderer of ['canvas', 'svg']) {
            const tag = s => s + '/' + renderer;
            // The reported map: the plot keeps the column's width, the seven
            // entries wrap, and one correction re-embed does it.
            await draw('map', renderer, 405);
            let m = measure(tag('map 405'), fixture.groups);
            check(fills(m, 405), tag('map 405') + ': plot does not fill the column ' + JSON.stringify(m));
            check(m.rows >= 2 && m.cols < 7, tag('map 405') + ': legend not wrapped ' + JSON.stringify(m));
            check(fits().length === 1 && fits()[0].refits === 1, tag('map 405') + ': legend re-embeds ' + JSON.stringify(fits()));
            check(embeds === 2, tag('map 405') + ': ' + embeds + ' embeds');
            // Wider: back to one row. A resize's embed lays the legend out for
            // its own width from the entries already measured, so no resize
            // draws a row that does not fit and re-embeds for it. (The
            // page's resize observer may re-embed once more after the
            // explicit resize; that is not the legend's.)
            await resize(780);
            m = measure(tag('map 780'), fixture.groups);
            check(m.rows === 1 && m.cols === 7, tag('map 780') + ': legend still wrapped ' + JSON.stringify(m));
            check(fills(m, 780), tag('map 780') + ': plot does not fill the column ' + JSON.stringify(m));
            check(fits()[0].refits === 1, tag('map 780') + ': the resize re-embedded for the legend');
            // Narrower: more rows.
            await resize(300);
            m = measure(tag('map 300'), fixture.groups);
            check(m.rows >= 3, tag('map 300') + ': ' + m.rows + ' legend rows');
            check(fills(m, 300), tag('map 300') + ': plot does not fill the column ' + JSON.stringify(m));
            check(fits()[0].refits === 1, tag('map 300') + ': the resize re-embedded for the legend');

            // A bottom legend on a scatter does the same.
            const nine = Array.from({length: 9}, (_, i) => 'Group ' + (i + 1));
            await draw('bottom', renderer, 405);
            m = measure(tag('bottom 405'), nine);
            check(m.rows >= 2, tag('bottom 405') + ': legend not wrapped');
            check(m.width > 300, tag('bottom 405') + ': plot width ' + m.width);

            // A legend whose row fits keeps it, with no legend re-embed.
            await draw('few', renderer, 405);
            m = measure(tag('few 405'), ['Group 1', 'Group 2', 'Group 3']);
            check(m.rows === 1, tag('few 405') + ': ' + m.rows + ' legend rows');
            check(fits().every(f => !f.refits), tag('few 405') + ': legend re-embedded');
            // New rows bring more entries than fit: the relayout wraps them,
            // and the plot keeps its width.
            const wide = m.width;
            embeds = 0;
            AoV.updateData('legends', fixture.more);
            await pause(); await ready(); await pause(); await ready();
            m = measure(tag('few + rows'), nine);
            check(m.rows >= 2, tag('few + rows') + ': legend not wrapped after the data change');
            check(m.width >= wide - 10 && m.width > 300, tag('few + rows') + ': plot width ' + m.width + ' (was ' + wide + ')');
            check(fits().filter(f => f.refits === 1).length === 1, tag('few + rows') + ': legend not wrapped by the relayout');
            // One re-embed wraps the legend; the new rows' y tick labels can
            // need less room than the first rows' did, and the width
            // correction then widens the plot back once (svg: 352 → 361 px).
            check(embeds <= 3, tag('few + rows') + ': ' + embeds + ' embeds');
            // Entries that go and come back stay inside the column.
            AoV.updateData('legends', fixture.more.slice(0, 2));
            await pause(); await ready(); await pause(); await ready();
            measure(tag('few - rows'), ['Group 1', 'Group 2']);
            AoV.updateData('legends', fixture.more);
            await pause(); await ready(); await pause(); await ready();
            m = measure(tag('few + rows again'), nine);
            check(m.rows >= 2 && m.width > 300, tag('few + rows again') + ': ' + JSON.stringify(m));

            // An authored column count is the author's.
            await draw('authored', renderer, 780);
            m = measure(tag('authored 780'), nine);
            check(m.cols === 2, tag('authored 780') + ': ' + m.cols + ' columns, not the authored 2');
            check(fits().every(f => f.fixed), tag('authored 780') + ': authored legend registered as wrappable');

            // A legend beside the plot is not wrapped: it narrows the plot,
            // as before.
            await draw('right', renderer, 405);
            m = measure(tag('right 405'), nine);
            check(m.cols === 1 && m.rows === 9, tag('right 405') + ': right legend laid out ' + JSON.stringify(m));
            check(m.width < 375, tag('right 405') + ': plot width ' + m.width);
        }
    } catch (error) { failures.push(error.stack || String(error)); }
    finally { window.vegaEmbed = originalEmbed; }
    const result = document.createElement('pre');
    result.id = 'aov-fit-width-legends-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.append(result);
})();
