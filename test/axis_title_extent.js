(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    const specs = window.AOV_AXIS_TITLES;
    const column = document.getElementById('title-column');
    async function ready() {
        for (let i = 0; i < 800; i++) {
            if (AoV.views.titled && !AoV._inFlight.titled) {
                // A correction re-embed is scheduled after the paint it measures.
                for (let k = 0; k < 5; k++) await pause();
                if (!AoV._inFlight.titled) return;
            }
            await pause();
        }
        throw new Error('plot did not finish embedding');
    }
    // The drawn boxes of the title "Parameter" and of the category labels, in the drawing's px.
    function measure() {
        const titles = [], labels = [];
        (function walk(node, x, y) {
            const mark = node.mark;
            if (mark && mark.marktype === 'group') { x += node.x || 0; y += node.y || 0; }
            if (mark && mark.marktype === 'text' && node.bounds) {
                const text = [].concat(node.text).join(' ');
                const box = {text, x1: x + node.bounds.x1, x2: x + node.bounds.x2, y1: y + node.bounds.y1, y2: y + node.bounds.y2};
                if (text === 'Parameter') titles.push(box);
                else if (mark.role === 'axis-label' && /[A-Za-z]/.test(text)) labels.push(box);
            }
            (node.items || []).forEach(child => walk(child, x, y));
        })(AoV.views.titled.scenegraph().root, 0, 0);
        return {titles, labels};
    }
    const crossed = m => m.titles.some(t => m.labels.some(l => t.x1 < l.x2 && l.x1 < t.x2 && t.y1 < l.y2 && l.y1 < t.y2));
    async function draw(name, renderer, width) {
        column.style.width = width + 'px';
        await AoV.embed('titled', structuredClone(specs[name]), {renderer, actions: false});
        await ready();
        return measure();
    }
    try {
        for (const renderer of ['canvas', 'svg']) {
            // The control: with Vega's own limit the title is drawn through the label.
            const old = await draw('old', renderer, 1000);
            check(old.titles.length === 1 && old.labels.length === 3, renderer + ' old: ' + JSON.stringify(old));
            check(crossed(old), renderer + ' old: the title is clear of the labels ' + JSON.stringify(old));
            for (const name of ['lying', 'upright', 'panels']) for (const width of [1000, 420]) {
                const m = await draw(name, renderer, width), tag = [renderer, name, width].join(' ');
                check(m.titles.length > 0 && m.labels.length > 1, tag + ': ' + JSON.stringify(m));
                check(!crossed(m), tag + ': the title crosses a label ' + JSON.stringify(m));
            }
            // Labels within 200 px: the same drawing as before.
            check(JSON.stringify(await draw('short', renderer, 1000)) === JSON.stringify(await draw('old_short', renderer, 1000)),
                renderer + ' short: the drawing changed');
        }
    } catch (error) { failures.push(String(error && error.stack || error)); }
    const out = document.createElement('pre');
    out.id = 'aov-axis-title-results';
    out.textContent = JSON.stringify({checks, failures});
    document.body.append(out);
})();
