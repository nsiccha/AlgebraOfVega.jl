(async function () {
    const failures = [];
    let checks = 0, embeds = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    const {specs, long, short, letters, unbroken} = window.AOV_HEADINGS;
    const column = document.getElementById('headings-column');
    const originalEmbed = window.vegaEmbed;
    window.vegaEmbed = function (...args) {
        if (++embeds > 12) throw new Error('fitting did not converge');
        return originalEmbed(...args);
    };
    async function ready() {
        for (let i = 0; i < 800; i++) {
            if (AoV.views.headings && !AoV._inFlight.headings) {
                // A correction re-embed is scheduled after the paint it measures.
                for (let k = 0; k < 5; k++) await pause();
                if (!AoV._inFlight.headings) return;
            }
            await pause();
        }
        throw new Error('plot did not finish embedding');
    }
    // The row headings as drawn, top to bottom, in the drawing's px: the
    // titles beside the row header and footer groups, or beside each panel of
    // a stack. `panel` is the heading's panel (or its row header's) as drawn.
    function measure() {
        const view = AoV.views.headings, heads = [];
        const headed = (mark) => mark && mark.marktype === 'group' &&
            (mark.role === 'row-header' || mark.role === 'row-footer' || /^concat_\d+_group$/.test(mark.name || ''));
        (function walk(node, x, y) {
            const mark = node.mark;
            if (mark && mark.marktype === 'group') { x += node.x || 0; y += node.y || 0; }
            const beside = m => m.role === 'title' && m.items[0] && (m.items[0].orient === 'left' || m.items[0].orient === 'right');
            if (headed(mark)) (node.items || []).filter(beside).forEach(m => (function text(n, dx, dy) {
                if (n.mark && n.mark.role === 'title-text') {
                    if (n.bounds && [].concat(n.text).join('').trim()) heads.push({lines: [].concat(n.text), angle: n.angle, fontSize: n.fontSize,
                        x1: dx + n.bounds.x1, x2: dx + n.bounds.x2, y1: dy + n.bounds.y1, y2: dy + n.bounds.y2,
                        panel: {x, y1: y, y2: y + node.height, width: node.width || 0}});
                    return;
                }
                const group = n.mark && n.mark.marktype === 'group';
                (n.items || []).forEach(c => text(c, dx + (group ? n.x || 0 : 0), dy + (group ? n.y || 0 : 0)));
            })(m, x, y));
            (node.items || []).forEach(c => walk(c, x, y));
        })(view.scenegraph().root, 0, 0);
        heads.sort((a, b) => a.panel.y1 - b.panel.y1);
        const frame = column.querySelector('.aov-plot-area');
        return {heads, overhang: frame.scrollWidth - frame.clientWidth, remedies: AoV._fitRemedies.headings || {}};
    }
    async function draw(name, renderer, width) {
        embeds = 0;
        column.style.width = (width || 1200) + 'px';
        const spec = structuredClone(specs[name]), before = JSON.stringify(spec);
        await AoV.embed('headings', spec, {renderer, actions: false});
        await ready();
        check(JSON.stringify(spec) === before, name + ': mutated input');
        return measure();
    }
    const flat = h => Math.abs(h.angle || 0) < 1;
    const brief = m => JSON.stringify(m.heads.map(h => [h.lines.join(' / '), Math.round(h.y1), Math.round(h.y2)]));
    // Every name whole and in order, and each clear of the next one.
    const readable = (tag, m, names) => {
        check(JSON.stringify(m.heads.map(h => h.lines.join(' '))) === JSON.stringify(names), tag + ': headings ' + brief(m));
        m.heads.forEach((h, i) => {
            const next = m.heads[i + 1];
            if (next) check(next.y1 >= h.y2 + 0.5, tag + ': "' + h.lines.join(' ') + '" runs into the next heading ' + brief(m));
            const off = (h.y1 + h.y2) / 2 - (h.panel.y1 + h.panel.y2) / 2;
            check(Math.abs(off) < 2, tag + ': "' + h.lines.join(' ') + '" is ' + off.toFixed(1) + ' px off its panel\'s middle');
        });
    };
    const turned = (tag, m, most) => {
        check(m.heads.every(h => !flat(h)), tag + ': a heading stands level');
        check(m.heads.every(h => h.lines.length <= most), tag + ': more than ' + most + ' lines ' + brief(m));
        check(!m.remedies.headingsLevel, tag + ': levelled ' + JSON.stringify(m.remedies));
    };
    // Level headings end at the panel side of their column, all at one x.
    const level = (tag, m, side) => {
        check(m.heads.every(flat), tag + ': a heading is turned');
        const ends = m.heads.map(h => side === 'right' ? h.x1 : h.x2);
        check(Math.max(...ends) - Math.min(...ends) < 1.5, tag + ': level headings end at ' + ends.map(x => x.toFixed(1)));
        check(m.heads.every(h => side === 'right' ? h.x1 >= h.panel.x : h.x2 <= h.panel.x), tag + ': a level heading lies over its panel');
    };
    try {
        for (const renderer of ['canvas', 'svg']) {
            const tag = s => s + '/' + renderer;
            // The reported figure: two lines within each 140 px panel, in the
            // first drawing.
            let m = await draw('reported', renderer);
            readable(tag('reported'), m, long);
            turned(tag('reported'), m, 2);
            check(m.heads.every(h => h.lines.length === 2 && h.y2 - h.y1 <= 156), tag('reported') + ': ' + brief(m));
            check(embeds === 1, tag('reported') + ': ' + embeds + ' embeds');
            check(m.overhang <= 0, tag('reported') + ': the frame scrolls by ' + m.overhang + ' px');
            // So also where the runtime does not size the figure.
            m = await draw('fixed', renderer);
            readable(tag('fixed'), m, long);
            turned(tag('fixed'), m, 2);
            // Panels that size themselves by their own categories, and a
            // figure of one view per column.
            m = await draw('free', renderer);
            readable(tag('free'), m, long);
            turned(tag('free'), m, 2);
            m = await draw('columns', renderer);
            readable(tag('columns'), m, long);
            turned(tag('columns'), m, 2);
            // A larger font takes more lines.
            m = await draw('large', renderer);
            readable(tag('large'), m, long);
            turned(tag('large'), m, 3);
            check(m.heads.every(h => h.fontSize === 15 && h.lines.length > 1) && m.heads.some(h => h.lines.length === 3), tag('large') + ': ' + brief(m));
            m = await draw('beside', renderer);
            check(m.heads.length === 5, tag('beside') + ': ' + brief(m));
            turned(tag('beside'), m, 1);
            // Headings that fit are drawn as before.
            m = await draw('short', renderer);
            readable(tag('short'), m, short);
            turned(tag('short'), m, 1);
            check(embeds === 1, tag('short') + ': ' + embeds + ' embeds');
            // Panels lower than the headings' words: all stand level.
            for (const name of ['low', 'two', 'right']) {
                m = await draw(name, renderer);
                readable(tag(name), m, long);
                level(tag(name), m, name === 'right' ? 'right' : 'left');
                check(m.overhang <= 0, tag(name) + ': the frame scrolls by ' + m.overhang + ' px');
            }
            m = await draw('unbroken', renderer);
            readable(tag('unbroken'), m, unbroken);
            level(tag('unbroken'), m, 'left');
            // The author's own layout: an upright angle only breaks, a level
            // one and a cut label stay as they were.
            m = await draw('upright', renderer);
            readable(tag('upright'), m, long);
            check(m.heads.every(h => !flat(h)) && !m.remedies.headingsLevel, tag('upright') + ': levelled');
            m = await draw('level', renderer);
            check(m.heads.every(h => flat(h) && h.lines.length === 1), tag('level') + ': ' + brief(m));
            m = await draw('limit', renderer);
            check(m.heads.every(h => !flat(h) && h.lines.length === 1 && h.y2 - h.y1 <= 62), tag('limit') + ': ' + brief(m));
            // A stack of panels with a Y scale each.
            m = await draw('stack', renderer);
            readable(tag('stack'), m, long);
            turned(tag('stack'), m, 3);
            m = await draw('stacklow', renderer);
            readable(tag('stacklow'), m, long);
            level(tag('stacklow'), m, 'left');
            // A narrower frame keeps them readable, and a new spec starts anew.
            m = await draw('low', renderer, 700);
            readable(tag('low 700'), m, long);
            level(tag('low 700'), m, 'left');
            m = await draw('short', renderer, 700);
            readable(tag('short 700'), m, short);
            turned(tag('short 700'), m, 1);
            // Rows with longer names arrive in a drawn figure.
            embeds = 0;
            const rows = structuredClone(AoV._cur.headings.spec.data.values);
            rows.forEach(r => { r.name = long[short.indexOf(r.name)]; });
            AoV.updateData('headings', rows);
            await ready();
            m = measure();
            readable(tag('new rows'), m, long);
            turned(tag('new rows'), m, 3);
        }
        // Turned headings beside low panels stand level once rows with longer
        // names arrive, whether or not the runtime sizes the figure, and
        // level ones take the lines the new names need.
        for (const name of ['letters', 'letters_fixed']) {
            let m = await draw(name, 'canvas');
            readable(name, m, letters);
            turned(name, m, 1);
            const rows = structuredClone(AoV._cur.headings.spec.data.values), names = rows.map(r => r.name);
            for (const next of [long, unbroken, short]) {
                embeds = 0;
                AoV.updateData('headings', rows.map((r, i) => Object.assign({}, r, {name: next[letters.indexOf(names[i])]})));
                await ready();
                m = measure();
                readable(name + ' rows ' + next[0], m, next);
                level(name + ' rows ' + next[0], m, 'left');
            }
        }
    } catch (err) {
        failures.push(String(err && err.stack || err));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-row-headings-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
