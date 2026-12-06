(async function () {
    const failures = [];
    let checks = 0, embeds = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    const fixture = window.AOV_GUIDES;
    const column = document.getElementById('guide-column');
    const originalEmbed = window.vegaEmbed;
    window.vegaEmbed = function (...args) {
        if (++embeds > 20) throw new Error('fitting did not converge');
        return originalEmbed(...args);
    };
    async function ready(win = window) {
        for (let i = 0; i < 500; i++) {
            if (win.AoV?.views.guide && !win.AoV._inFlight.guide) return;
            await pause();
        }
        throw new Error('guide did not finish embedding');
    }
    function measure(label, win = window, fixed = false) {
        const view = win.AoV.views.guide;
        const el = win.document.getElementById('guide');
        const drawing = el.querySelector('canvas.marks,svg.marks');
        const origin = view.origin(), pad = view.padding();
        const texts = [];
        (function walk(item, x, y) {
            if (item.mark?.marktype === 'text' && /^(axis|legend)-(title|label)$/.test(item.mark.role) && item.opacity !== 0) {
                const b = item.bounds;
                // A label broken onto two lines (_labelBreaksPatch) keeps every word.
                texts.push({text: Array.isArray(item.text) ? item.text.join(' ') : String(item.text), role: item.mark.role,
                    x1: x + b.x1, x2: x + b.x2, y1: y + b.y1, y2: y + b.y2});
            }
            const group = item.mark?.marktype === 'group';
            for (const child of item.items || []) walk(child,
                x + (group ? item.x || 0 : 0), y + (group ? item.y || 0 : 0));
        })(view.scenegraph().root, origin[0] + pad.left, origin[1] + pad.top);
        const outside = texts.filter(t => t.x1 < -0.5 || t.y1 < -0.5 ||
            t.x2 > drawing.clientWidth + 0.5 || t.y2 > drawing.clientHeight + 0.5);
        check(texts.some(t => t.role === 'axis-title' && t.text === fixture.title), label + ': full x title missing');
        check(outside.length === 0, label + ': clipped guides ' + JSON.stringify(outside));
        check(view.height() === 160, label + ': plot height ' + view.height());
        check(view.width() >= 100, label + ': plot width ' + view.width());
        if (!fixed) {
            const budget = win.AoV._computedWidths.guide?.budget;
            // When narrowing the plot no longer narrows the figure (its
            // single-line x title is what overflows), the plot keeps the
            // width it had, inside the frame, instead of dropping to 100 px.
            const held = win.AoV._corrections?.guide?.stuck === true && view.width() < budget;
            check(drawing.clientWidth <= budget + 2 || view.width() === 100 || held,
                label + ': overflow before plot floor, drawing=' + drawing.clientWidth + ', budget=' + budget +
                ', plot=' + view.width());
            const frame = el.closest('.aov-plot-area');
            check(win.getComputedStyle(frame).overflowX === 'auto', label + ': no scrolling frame');
            check(win.document.documentElement.scrollWidth <= win.innerWidth,
                label + ': chart widens the page');
        }
        return texts;
    }
    async function draw(name, renderer, width) {
        embeds = 0;
        column.style.width = width + 'px';
        const spec = structuredClone(fixture.specs[name]);
        const before = JSON.stringify(spec);
        await AoV.embed('guide', spec, {renderer, actions:false});
        await ready();
        check(JSON.stringify(spec) === before, name + ': mutated input');
        const texts = measure(name + '/' + renderer + '/' + width, window, name === 'fixed');
        if (name === 'top' || name === 'right') check(fixture.groups.every(g => texts.some(t => t.role === 'legend-label' && t.text === g)),
            name + ': legend entries missing');
    }
    try {
        for (const renderer of ['canvas', 'svg']) {
            for (const name of ['top', 'right', 'line', 'end', 'bare']) {
                for (const width of [220, 328, 478, 780]) await draw(name, renderer, width);
            }
            await draw('fixed', renderer, 220);
            check(AoV.views.guide.width() === 180, 'explicit width changed');
            check(!AoV._resizeReembed('guide'), 'explicit width resized');
            await draw('capped', renderer, 780);
            check(AoV._computedWidths.guide.budget === 420, 'max_width lost');
            await draw('line', renderer, 478);
            embeds = 0;
            column.style.width = '220px';
            check(AoV._resizeReembed('guide'), 'resize not handled');
            await ready();
            measure('resized/' + renderer);
            embeds = 0;
            AoV.updateData('guide', [{x:1, y:1e10}, {x:2, y:2e10}]);
            await ready();
            // Data changes schedule their own asynchronous relayout.
            await pause(); await ready();
            measure('updated rows/' + renderer);
            await draw('end', renderer, 220);
            AoV.remapEncoding('guide', {column:'y'});
            await ready();
            embeds = 0;
            AoV.remapEncoding('guide', {column:null});
            await ready();
            measure('unwrapped/' + renderer);
            check(AoV._origSpecs.guide.config.axisX.titleAnchor === 'end', 'end anchor lost');
        }
        // A saved card renders the same complete guides using only its inlined
        // assets, at a width narrower than the single-line title.
        await draw('top', 'canvas', 328);
        let saved;
        const trigger = AoV._triggerDownload;
        AoV._triggerDownload = text => { saved = text; };
        try { await AoV.downloadPlotHtml('guide', 'guides'); }
        finally { AoV._triggerDownload = trigger; }
        const frame = document.createElement('iframe');
        frame.style.cssText = 'width:328px;height:400px;border:0';
        const loaded = new Promise(resolve => frame.addEventListener('load', resolve, {once:true}));
        frame.srcdoc = saved;
        document.body.append(frame);
        await loaded;
        await ready(frame.contentWindow);
        measure('saved HTML', frame.contentWindow);
        frame.remove();
    } catch (error) { failures.push(error.stack || String(error)); }
    finally { window.vegaEmbed = originalEmbed; }
    const result = document.createElement('pre');
    result.id = 'aov-fit-width-guides-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.append(result);
})();
