(async function () {
    const failures = [];
    const warnings = [];
    const origWarn = console.warn;
    console.warn = function (...args) {
        warnings.push(args.map(String).join(' '));
        return origWarn.apply(console, args);
    };
    let checks = 0, embeds = 0;
    const check = (ok, msg) => { checks++; if (!ok) failures.push(msg); };
    const pause = (ms) => new Promise(r => setTimeout(r, ms || 10));
    const specs = window.AOV_LGT_SPECS, texts = window.AOV_LGT_TEXTS;
    const fixedHost = document.getElementById('fixed-host');
    const narrowCol = document.getElementById('narrow-col');
    const origEmbed = window.vegaEmbed;
    window.vegaEmbed = function (...args) {
        if (++embeds > 20) throw new Error('fitting did not converge');
        return origEmbed(...args);
    };

    async function ready(id) {
        for (let i = 0; i < 800; i++) {
            if (AoV.views[id] && !AoV._inFlight[id]) {
                await pause(15); await pause(15);
                if (!AoV._inFlight[id]) return AoV.views[id];
            }
            await pause(10);
        }
        throw new Error(id + ': embed did not settle');
    }

    function inspectLegend(view) {
        let grad = null, title = null, orient = null;
        (function walk(n) {
            if (!n) return;
            const m = n.mark;
            if (m && m.role === 'legend') orient = n.orient;
            if (m && m.role === 'legend-gradient') grad = n;
            if (m && m.role === 'legend-title') title = n;
            (n.items || []).forEach(walk);
        })(view.scenegraph().root);
        return { grad, title, orient };
    }

    function sampleGradient(el, view, grad) {
        const canvas = el.querySelector('canvas');
        const ctx = canvas.getContext('2d');
        const scale = canvas.width / canvas.getBoundingClientRect().width;
        function pageXY(dx, dy) {
            let x = grad.bounds.x1 + dx, y = grad.bounds.y1 + dy;
            for (let g = grad.mark.group; g; g = g.mark && g.mark.group) { x += g.x || 0; y += g.y || 0; }
            const o = view.origin(), p = view.padding();
            return [Math.round((x + o[0] + p.left) * scale), Math.round((y + o[1] + p.top) * scale)];
        }
        const h = grad.bounds.y2 - grad.bounds.y1;
        const w = grad.bounds.x2 - grad.bounds.x1;
        const [tx, ty] = pageXY(w / 2, Math.min(4, h / 4));
        const [bx, by] = pageXY(w / 2, Math.max(h - 4, 3 * h / 4));
        const overWhite = rgba => {
            const a = rgba[3] / 255;
            return [
                Math.round(rgba[0] * a + 255 * (1 - a)),
                Math.round(rgba[1] * a + 255 * (1 - a)),
                Math.round(rgba[2] * a + 255 * (1 - a))
            ];
        };
        return {
            top: overWhite(ctx.getImageData(tx, ty, 1, 1).data),
            bot: overWhite(ctx.getImageData(bx, by, 1, 1).data)
        };
    }

    const nearRGB = (got, want, tol) =>
        got.every((v, i) => Math.abs(v - want[i]) <= tol);

    async function embedFixed(name, renderer) {
        embeds = 0;
        const id = 'fx-' + name + '-' + renderer;
        const div = document.createElement('div');
        div.id = id;
        fixedHost.appendChild(div);
        await AoV.embed(id, structuredClone(specs[name]), { renderer, actions: false });
        const view = await ready(id);
        return { el: div, view };
    }

    function measureNarrow() {
        const view = AoV.views.narrow, el = document.getElementById('narrow');
        const drawing = el.querySelector('canvas.marks,svg.marks'), frame = el.closest('.aov-plot-area');
        const info = AoV._computedWidths.narrow || {};
        const lg = inspectLegend(view);
        const lines = lg.title ? [].concat(lg.title.text) : [];
        return {
            drawing: drawing.clientWidth,
            budget: info.budget,
            scrolls: frame.scrollWidth > frame.clientWidth + 1,
            overhang: frame.scrollWidth - frame.clientWidth,
            orient: lg.orient,
            lines,
            text: lines.join(' '),
            remedies: (AoV._fitRemedies || {}).narrow || {}
        };
    }

    async function drawNarrow(name, renderer, width) {
        embeds = 0;
        narrowCol.style.width = width + 'px';
        const spec = structuredClone(specs[name]);
        const before = JSON.stringify(spec);
        await AoV.embed('narrow', spec, { renderer, actions: false });
        await ready('narrow');
        check(JSON.stringify(spec) === before, name + ': mutated input');
        return measureNarrow();
    }

    try {
        // --- 1. Gradient opacity & untruncated title checks (canvas + SVG) ---
        for (const renderer of ['canvas', 'svg']) {
            // Layered Lines(0.65) + Scatter continuous: full opacity colormap & full title.
            const lay = await embedFixed('layered', renderer);
            const layLg = inspectLegend(lay.view);
            check(layLg.grad && layLg.grad.opacity === 1, 'layered/' + renderer + ': gradient opacity ' + (layLg.grad && layLg.grad.opacity));
            check(layLg.title && layLg.title.limit === 0, 'layered/' + renderer + ': title limit ' + (layLg.title && layLg.title.limit));
            check(layLg.title && layLg.title.text === texts.long_title, 'layered/' + renderer + ': title text ' + (layLg.title && layLg.title.text));
            if (renderer === 'canvas') {
                const px = sampleGradient(lay.el, lay.view, layLg.grad);
                // #1757ac = (23, 87, 172), #84b9f3 = (132, 185, 243)
                check(nearRGB(px.top, [23, 87, 172], 14), 'layered/canvas: top gradient pixel ' + JSON.stringify(px.top) + ' expected ~[23,87,172]');
                check(nearRGB(px.bot, [132, 185, 243], 14), 'layered/canvas: bot gradient pixel ' + JSON.stringify(px.bot) + ' expected ~[132,185,243]');
            } else {
                const svgText = lay.el.querySelector('svg').textContent;
                check(svgText.includes(texts.long_title) && !svgText.includes('…'), 'layered/svg: title rendered whole');
            }

            // Positive control: authored gradientOpacity=0.65, titleLimit=180 still applies.
            const ctrl = await embedFixed('ctrl_opacity', renderer);
            const ctrlLg = inspectLegend(ctrl.view);
            check(ctrlLg.grad && ctrlLg.grad.opacity === 0.65, 'ctrl_opacity/' + renderer + ': gradient opacity ' + (ctrlLg.grad && ctrlLg.grad.opacity));
            check(ctrlLg.title && ctrlLg.title.limit === 180, 'ctrl_opacity/' + renderer + ': title limit ' + (ctrlLg.title && ctrlLg.title.limit));
            if (renderer === 'canvas') {
                const px = sampleGradient(ctrl.el, ctrl.view, ctrlLg.grad);
                // 0.65 over white: (105, 147, 203)
                check(nearRGB(px.top, [105, 147, 203], 14), 'ctrl_opacity/canvas: control top pixel ' + JSON.stringify(px.top) + ' expected ~[105,147,203]');
            } else {
                const svgText = ctrl.el.querySelector('svg').textContent;
                check(svgText.includes('…'), 'ctrl_opacity/svg: positive control truncates title');
            }

            // Per-encoding override wins over config defaults.
            const enc = await embedFixed('enc_override', renderer);
            const encLg = inspectLegend(enc.view);
            check(encLg.grad && encLg.grad.opacity === 0.4, 'enc_override/' + renderer + ': gradient opacity ' + (encLg.grad && encLg.grad.opacity));
            check(encLg.title && encLg.title.limit === 100, 'enc_override/' + renderer + ': title limit ' + (encLg.title && encLg.title.limit));

            // Single plain Scatter (default point opacity 0.7) and single translucent Lines (0.4): gradient stays 1.
            for (const name of ['single_scatter', 'single_line']) {
                const one = await embedFixed(name, renderer);
                const lg = inspectLegend(one.view);
                check(lg.grad && lg.grad.opacity === 1, name + '/' + renderer + ': gradient opacity ' + (lg.grad && lg.grad.opacity));
                check(lg.title && lg.title.limit === 0, name + '/' + renderer + ': title limit ' + (lg.title && lg.title.limit));
            }

            // Categorical legend keeps full untruncated title.
            const cat = await embedFixed('cat_long', renderer);
            const catLg = inspectLegend(cat.view);
            check(catLg.title && catLg.title.limit === 0 && catLg.title.text === texts.long_title,
                'cat_long/' + renderer + ': title ' + JSON.stringify(catLg.title && {text: catLg.title.text, limit: catLg.title.limit}));
            if (renderer === 'svg') {
                const svgText = cat.el.querySelector('svg').textContent;
                check(svgText.includes(texts.long_title) && !svgText.includes('…'), 'cat_long/svg: title rendered whole');
            }
        }

        // --- 2. Narrow-frame legend title breaking (light + dark, canvas + SVG) ---
        await ready('narrow');
        for (const theme of ['light', 'dark']) {
            document.documentElement.dataset.theme = theme;
            await pause(20);
            if (AoV.views.narrow) await ready('narrow');
            for (const renderer of (theme === 'light' ? ['canvas', 'svg'] : ['canvas'])) {
                const tag = (s, w) => s + ' ' + w + '/' + renderer + '/' + theme;
                const fits = (t, m) => {
                    check(!m.scrolls, t + ': scrolls by ' + m.overhang + ' px');
                    check(m.drawing <= m.budget + 1, t + ': drawing ' + m.drawing + ' in ' + m.budget);
                };

                // Unauthored side legend with very long title: moves above, where it starts at the figure's left edge, and breaks its title.
                let m = await drawNarrow('side_long', renderer, 281);
                fits(tag('side_long', 281), m);
                check(m.orient === 'top', tag('side_long', 281) + ': orient ' + m.orient);
                check(m.lines.length >= 2 && m.text === texts.very_long_title, tag('side_long', 281) + ': lines ' + JSON.stringify(m.lines));
                check(m.remedies.legendTop && !m.remedies.legendLeft && m.remedies.legendTitleBreak,
                    tag('side_long', 281) + ': remedies ' + JSON.stringify(m.remedies));

                // Widening the same plot restores the unbroken 1-line side legend.
                embeds = 0;
                narrowCol.style.width = '980px';
                check(AoV._resizeReembed('narrow'), tag('side_long resize', 980) + ': resize not handled');
                await ready('narrow');
                m = measureNarrow();
                fits(tag('side_long resize', 980), m);
                check(m.orient === 'right', tag('side_long resize', 980) + ': orient ' + m.orient);
                check(m.lines.length === 1 && m.text === texts.very_long_title, tag('side_long resize', 980) + ': lines ' + JSON.stringify(m.lines));

                // Authored right legend: stays on right, wraps its long title so figure fits.
                m = await drawNarrow('authored_right', renderer, 281);
                fits(tag('authored_right', 281), m);
                check(m.orient === 'right', tag('authored_right', 281) + ': orient ' + m.orient);
                check(m.lines.length >= 2 && m.text === texts.med_title, tag('authored_right', 281) + ': lines ' + JSON.stringify(m.lines));
                check(m.remedies.legendTitleBreak && !m.remedies.legendTop, tag('authored_right', 281) + ': remedies ' + JSON.stringify(m.remedies));

                // Authored left legend: stays on left, wraps its long title so figure fits.
                m = await drawNarrow('authored_left', renderer, 281);
                fits(tag('authored_left', 281), m);
                check(m.orient === 'left', tag('authored_left', 281) + ': orient ' + m.orient);
                check(m.lines.length >= 2 && m.text === texts.med_title, tag('authored_left', 281) + ': lines ' + JSON.stringify(m.lines));
                check(m.remedies.legendTitleBreak && !m.remedies.legendTop, tag('authored_left', 281) + ': remedies ' + JSON.stringify(m.remedies));

                // Authored bottom legend with very long title: anchors left and breaks title.
                m = await drawNarrow('authored_bottom', renderer, 281);
                fits(tag('authored_bottom', 281), m);
                check(m.orient === 'bottom', tag('authored_bottom', 281) + ': orient ' + m.orient);
                check(m.lines.length >= 2 && m.text === texts.very_long_title, tag('authored_bottom', 281) + ': lines ' + JSON.stringify(m.lines));
                check(m.remedies.legendTitleBreak && !m.remedies.legendTop, tag('authored_bottom', 281) + ': remedies ' + JSON.stringify(m.remedies));

                // Unbreakable single-word legend title: does not loop, scrolls cleanly.
                m = await drawNarrow('unbreakable', renderer, 281);
                check(m.scrolls, tag('unbreakable', 281) + ': expected scroll for unbreakable title');
                check(!m.remedies.legendTitleBreak, tag('unbreakable', 281) + ': remedies ' + JSON.stringify(m.remedies));
                check(m.lines.length === 1, tag('unbreakable', 281) + ': lines ' + JSON.stringify(m.lines));

                // Authored multi-line array title stays untouched even when overflowing.
                m = await drawNarrow('authored_lines', renderer, 281);
                check(!m.remedies.legendTitleBreak, tag('authored_lines', 281) + ': remedies ' + JSON.stringify(m.remedies));
                check(JSON.stringify(m.lines) === JSON.stringify(['Measured concentration fraction', 'at initial screening visit']),
                    tag('authored_lines', 281) + ': lines ' + JSON.stringify(m.lines));
            }
        }

        check(warnings.length === 0, 'console warnings: ' + JSON.stringify(warnings));
    } catch (err) {
        failures.push('EXCEPTION: ' + (err && err.stack ? err.stack : String(err)));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-lgt-results';
    pre.textContent = JSON.stringify({ checks, failures });
    document.body.appendChild(pre);
})();
