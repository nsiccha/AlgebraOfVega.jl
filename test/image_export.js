(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(r => setTimeout(r, 10));
    const PAGE_DARK = [20, 24, 31], TEXT_DARK = 'rgba(200,210,220,1)';
    const PAGE_LIGHT = [250, 248, 240], TEXT_LIGHT = 'rgba(30,40,50,1)';
    async function ready(id, previous) {
        for (let i = 0; i < 400; i++) {
            const view = AoV.views[id];
            if (view && view !== previous && !AoV._inFlight[id]) { await view.runAsync(); return view; }
            await pause();
        }
        throw new Error('embed timeout: ' + id);
    }
    async function decode(url) {
        const image = new Image();
        await new Promise((resolve, reject) => { image.onload = resolve; image.onerror = reject; image.src = url; });
        const canvas = document.createElement('canvas');
        canvas.width = image.naturalWidth; canvas.height = image.naturalHeight;
        const ctx = canvas.getContext('2d'); ctx.drawImage(image, 0, 0);
        return {w: canvas.width, h: canvas.height, data: ctx.getImageData(0, 0, canvas.width, canvas.height).data};
    }
    const at = (img, x, y) => Array.from(img.data.slice((y * img.w + x) * 4, (y * img.w + x) * 4 + 3));
    const count = (img, test) => {
        let n = 0;
        for (let i = 0; i < img.data.length; i += 4) if (img.data[i + 3] === 255 && test(img.data[i], img.data[i + 1], img.data[i + 2])) n++;
        return n;
    };
    const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
    const drawn = id => { const c = document.querySelector('#' + id + ' canvas.marks'); return [c.width, c.height]; };
    async function svgOf(id, options) {
        const text = await (await fetch(await AoV.plotImageURL(id, 'svg', options))).text();
        return {text, doc: new DOMParser().parseFromString(text, 'image/svg+xml')};
    }
    const labels = svg => [...svg.doc.querySelectorAll('text')].map(t => t.textContent);
    const textFills = svg => [...new Set([...svg.doc.querySelectorAll('text')].map(t => t.getAttribute('fill')))];
    const points = svg => svg.doc.querySelectorAll('[aria-roledescription="point"]').length;
    function livePoints(view) {
        let n = 0;
        (function walk(item) {
            if (item.mark?.marktype === 'symbol' && item.datum?.x !== undefined) n++;
            (item.items || []).forEach(walk);
        })(view.scenegraph().root);
        return n;
    }
    async function rejects(promise, pattern, message) {
        let error = null;
        try { await promise; } catch (err) { error = String(err); }
        check(error !== null && pattern.test(error), message + ': ' + error);
    }
    try {
        const views = {};
        for (const id of ['ie-caption', 'ie-rows', 'ie-none', 'ie-frame', 'ie-refs', 'ie-lzoom',
            'ie-cells', 'ie-log', 'ie-lin', 'ie-stack', 'ie-user-sig', 'ie-look']) views[id] = await ready(id);
        const live = AoV.views['ie-caption'];
        const [w, h] = drawn('ie-caption');
        check(w > 600 && h > 150, 'drawn size ' + w + 'x' + h);

        // Before: the page's own look on screen (control for the colour checks).
        const pageSvg = await svgOf('ie-caption', {theme: 'page'});
        check(pageSvg.text.includes('rgb(20,24,31)'), 'page svg lacks the dark background');
        check(textFills(pageSvg).every(f => f === TEXT_DARK), 'page svg text not in the page colour: ' + textFills(pageSvg));
        check(pageSvg.text.includes('#4893e2'), 'page svg lacks the dark-page first category colour');

        // The default PNG: 2x, white, dark text, no page colour.
        const keyBefore = AoV._themeKeys['ie-caption'], widthsBefore = (AoV._computedWidths || {})['ie-caption'];
        check(widthsBefore !== undefined, 'the captioned plot has no sizing record to keep');
        const specRowsBefore = AoV._specRows['ie-caption'];
        const png = await decode(await AoV.plotImageURL('ie-caption', 'png'));
        check(png.w === 2 * w && png.h === 2 * h, 'png size ' + png.w + 'x' + png.h + ' for drawn ' + w + 'x' + h);
        check(same(at(png, 1, 1), [255, 255, 255]), 'png background ' + JSON.stringify(at(png, 1, 1)));
        check(count(png, (r, g, b) => same([r, g, b], PAGE_DARK)) === 0, 'png has the dark page colour');
        check(count(png, (r, g, b) => Math.max(r, g, b) < 60) > 100, 'png has no dark text');

        // The shown plot is unchanged.
        check(AoV.views['ie-caption'] === live, 'export replaced the view');
        check(live.background() === 'transparent', 'export left the live background ' + live.background());
        check(AoV._themeKeys['ie-caption'] === keyBefore, 'export changed the theme key');
        check((AoV._computedWidths || {})['ie-caption'] === widthsBefore, 'export replaced the sizing record');
        check(AoV._specRows['ie-caption'] === specRowsBefore, 'export replaced the spec rows');
        check(same(drawn('ie-caption'), [w, h]), 'export resized the drawing');

        // The default SVG: unscaled, light look.
        const svg = await svgOf('ie-caption');
        check(svg.doc.documentElement.getAttribute('width') === String(w) &&
            svg.doc.documentElement.getAttribute('height') === String(h),
            'svg size ' + svg.doc.documentElement.getAttribute('width') + 'x' + svg.doc.documentElement.getAttribute('height'));
        check(!svg.text.includes('rgb(20,24,31)'), 'svg has the dark page background');
        check(svg.text.includes('rgb(255,255,255)'), 'svg lacks the white background');
        check(textFills(svg).every(f => f === 'rgba(0,0,0,1)'), 'svg text not black: ' + textFills(svg));
        check(!svg.text.includes('#4893e2') && svg.text.includes('#4c78a8'), 'svg category colour is not the light one');
        check(same(labels(svg).sort(), labels(pageSvg).sort()), 'light and page svg differ in their texts');
        check(points(svg) === 40 && points(pageSvg) === 40, 'svg point counts ' + points(svg) + ', ' + points(pageSvg));

        // Page colours and other scales on request.
        const page = await decode(await AoV.plotImageURL('ie-caption', 'png', {theme: 'page'}));
        check(page.w === 2 * w && page.h === 2 * h, 'page png size ' + page.w + 'x' + page.h);
        check(same(at(page, 1, 1), PAGE_DARK), 'page png background ' + JSON.stringify(at(page, 1, 1)));
        const one = await decode(await AoV.plotImageURL('ie-caption', 'png', {scale: 1}));
        check(one.w === w && one.h === h, 'scale 1 size ' + one.w + 'x' + one.h);
        check(same(at(one, 1, 1), [255, 255, 255]), 'scale 1 background ' + JSON.stringify(at(one, 1, 1)));
        const three = await decode(await AoV.plotImageURL('ie-caption', 'png', {scale: 3, theme: 'light'}));
        check(three.w === 3 * w && three.h === 3 * h, 'scale 3 size ' + three.w + 'x' + three.h);

        // The zoom carries into the image. Control: unzoomed, the x axis reads to 40.
        check(labels(svg).includes('30') && labels(svg).includes('40'), 'unzoomed labels ' + labels(svg));
        // A wheel zoom sets both extents; the zoom (`grid`) follows them.
        check(['grid_x', 'grid_y'].every(n => n in (live.getState().signals || {})), 'no zoom signals grid_x, grid_y');
        live.signal('grid_x', [10, 20]).signal('grid_y', [-0.5, 0.5]); await live.runAsync();
        check(same(live.scale('x').domain(), [10, 20]), 'live zoom not applied (control) ' + live.scale('x').domain());
        const zoomed = await svgOf('ie-caption');
        check(!labels(zoomed).includes('30') && !labels(zoomed).includes('40') &&
            labels(zoomed).includes('10') && labels(zoomed).includes('20'), 'zoomed image labels ' + labels(zoomed));
        check(same(live.scale('x').domain(), [10, 20]), 'export changed the live zoom ' + live.scale('x').domain());

        // So does a legend selection: the other series fades, in the image too.
        const looks = svg => new Set([...svg.doc.querySelectorAll('[aria-roledescription="point"]')]
            .map(m => (m.getAttribute('opacity') || '') + '|' + (m.getAttribute('fill-opacity') || ''))).size;
        check(looks(zoomed) === 1, 'points differ before a selection (control): ' + looks(zoomed));
        // A click on the legend's "a" sets this signal (Vega-Lite's legend binding).
        live.signal('legend_selection_g_legend', 'a');
        await live.runAsync();
        check(live.data('legend_selection_store').length === 1, 'live legend selection not applied (control)');
        const selected = await svgOf('ie-caption');
        check(looks(selected) === 2, 'image points do not show the legend selection: ' + looks(selected));
        check(live.data('legend_selection_store').length === 1 && same(live.scale('x').domain(), [10, 20]),
            'export changed the live selection');

        // Rows appended to the shown plot are in the image; the plot keeps its own.
        AoV.appendData('ie-rows', [41, 42, 43, 44, 45].map(x => ({x, y: 0.5})));
        for (let i = 0; i < 400 && livePoints(AoV.views['ie-rows']) !== 45; i++) await pause();
        check(livePoints(AoV.views['ie-rows']) === 45, 'appended rows not drawn: ' + livePoints(AoV.views['ie-rows']));
        const rowsLive = AoV.views['ie-rows'], liveRows = AoV._liveRows['ie-rows'], rowSpec = AoV._specRows['ie-rows'];
        const name = Object.keys(liveRows || {})[0], firstRow = name && liveRows[name][0];
        const rowKeys = firstRow && JSON.stringify(Object.keys(firstRow).concat(Object.getOwnPropertySymbols(firstRow).map(String)));
        const rowsSvg = await svgOf('ie-rows');
        check(points(rowsSvg) === 45, 'image point count ' + points(rowsSvg));
        check(!rowsSvg.text.includes('rgb(20,24,31)'), 'rows svg has the dark page background');
        check(AoV._liveRows['ie-rows'] === liveRows && AoV._specRows['ie-rows'] === rowSpec, 'export replaced the live rows');
        check(firstRow && JSON.stringify(Object.keys(firstRow).concat(Object.getOwnPropertySymbols(firstRow).map(String))) === rowKeys,
            'export wrote onto the live rows');
        check(AoV.views['ie-rows'] === rowsLive && livePoints(rowsLive) === 45, 'export changed the shown rows');

        // A picker remap is in the image too: the rows plot with its axes swapped.
        AoV.remapEncoding('ie-rows', {x: 'y', y: 'x'});
        const remapped = await ready('ie-rows', rowsLive);
        const remapPage = await svgOf('ie-rows', {theme: 'page'}), remapLight = await svgOf('ie-rows');
        check(!same(labels(remapPage), labels(rowsSvg)), 'remap changed no label (control): ' + labels(remapPage).join(','));
        check(same(labels(remapLight), labels(remapPage)),
            'remapped image labels ' + labels(remapLight).join(',') + ' vs shown ' + labels(remapPage).join(','));
        check(points(remapLight) === 45 && livePoints(remapped) === 45, 'remapped image points ' + points(remapLight));
        check(!remapLight.text.includes('rgb(20,24,31)') && textFills(remapLight).every(f => f === 'rgba(0,0,0,1)'),
            'remapped image is not in the light look: ' + textFills(remapLight));

        // The shown frame of an animated figure is the image's frame.
        const framed = await ready('ie-frame');
        await AoV.setFrame('ie-frame', 0);
        check(livePoints(framed) === 3, 'frame 1 points (control) ' + livePoints(framed));
        const frame1 = await svgOf('ie-frame');
        check(points(frame1) === 3, 'image of frame 1 has ' + points(frame1) + ' points');
        await AoV.setFrame('ie-frame', 1);
        check(livePoints(framed) === 5, 'frame 2 points (control) ' + livePoints(framed));
        const frame2 = await svgOf('ie-frame');
        check(points(frame2) === 5, 'image of frame 2 has ' + points(frame2) + ' points');
        check(!frame2.text.includes('rgb(20,24,31)') && textFills(frame2).every(f => f === 'rgba(0,0,0,1)'),
            'frame image is not in the light look: ' + textFills(frame2));
        check(AoV._frames['ie-frame'].index === 1 && AoV.views['ie-frame'] === framed && livePoints(framed) === 5,
            'export changed the shown frame');

        // Reference labels that collide stand in rows above the plot, in the
        // image as on the page, and the image has the page's size.
        const refsView = await ready('ie-refs');
        const refRows = () => { try { return refsView.signal('aov_ref_rows') || {}; } catch (e) { return {}; } };
        for (let i = 0; i < 400 && !Object.values(refRows()).some(r => r > 0); i++) await pause();
        await refsView.runAsync();
        check(Object.values(refRows()).some(r => r > 0), 'reference labels not in rows on the page (control): ' + JSON.stringify(refRows()));
        const refLabels = svg => JSON.stringify([...svg.doc.querySelectorAll('text')]
            .filter(t => /forecast|nowcast/.test(t.textContent))
            .map(t => [t.textContent, t.getAttribute('transform')]));
        const svgSize = svg => [svg.doc.documentElement.getAttribute('width'), svg.doc.documentElement.getAttribute('height')].join('x');
        const refPage = await svgOf('ie-refs', {theme: 'page'}), refLight = await svgOf('ie-refs');
        check(refLabels(refLight) === refLabels(refPage), 'image reference labels ' + refLabels(refLight) + ' vs shown ' + refLabels(refPage));
        check(svgSize(refLight) === svgSize(refPage), 'image size ' + svgSize(refLight) + ' vs shown ' + svgSize(refPage));
        const [rw, rh] = drawn('ie-refs');
        const refPng = await decode(await AoV.plotImageURL('ie-refs', 'png'));
        check(refPng.w === 2 * rw && refPng.h === 2 * rh, 'reference png ' + refPng.w + 'x' + refPng.h + ' for drawn ' + rw + 'x' + rh);

        // A legend zoom is in the image: selecting "A" zooms the axes to it.
        const lzView = await ready('ie-lzoom');
        const lzBefore = labels(await svgOf('ie-lzoom', {theme: 'page'}));
        lzView.signal('legend_selection_g_legend', 'A');
        await lzView.runAsync();
        for (let i = 0; i < 400 && lzView.signal('aov_legend_zoom') === null; i++) await pause();
        await lzView.runAsync();
        const lzPage = await svgOf('ie-lzoom', {theme: 'page'}), lzLight = await svgOf('ie-lzoom');
        check(!same(labels(lzPage), lzBefore), 'legend zoom changed no label (control): ' + labels(lzPage).join(','));
        check(same(labels(lzLight), labels(lzPage)),
            'legend-zoomed image labels ' + labels(lzLight).join(',') + ' vs shown ' + labels(lzPage).join(','));

        // So is a facet cell's own zoom: a wheel over the first panel.
        const cellView = await ready('ie-cells');
        const cellBefore = labels(await svgOf('ie-cells', {theme: 'page'}));
        const cell = (function () {
            let found = null;
            (function find(mark, dx, dy) {
                (mark.items || []).forEach(it => {
                    if (found || mark.marktype !== 'group') return;
                    const gx = dx + (it.x || 0), gy = dy + (it.y || 0);
                    if (/(^|_)cell$/.test(mark.name || '')) { found = {x: gx, y: gy, w: it.width, h: it.height}; return; }
                    (it.items || []).forEach(m => find(m, gx, gy));
                });
            })(cellView.scenegraph().root, 0, 0);
            return found;
        })();
        check(!!cell, 'no facet cell found (control)');
        if (cell) {
            const canvas = document.querySelector('#ie-cells canvas'), r = canvas.getBoundingClientRect();
            const o = cellView.origin(), p = cellView.padding();
            const at = {bubbles: true, cancelable: true, pointerId: 1, isPrimary: true, pointerType: 'mouse',
                clientX: r.left + o[0] + p.left + cell.x + cell.w / 2, clientY: r.top + o[1] + p.top + cell.y + cell.h / 2};
            canvas.dispatchEvent(new PointerEvent('pointermove', at));
            canvas.dispatchEvent(new MouseEvent('mousemove', at));
            canvas.dispatchEvent(new WheelEvent('wheel', Object.assign({deltaY: -300, deltaMode: 0}, at)));
            await new Promise(resolve => setTimeout(resolve, 250));
            await cellView.runAsync();
        }
        const cellPage = await svgOf('ie-cells', {theme: 'page'}), cellLight = await svgOf('ie-cells');
        check(!same(labels(cellPage), cellBefore), 'cell zoom changed no label (control): ' + labels(cellPage).join(','));
        check(same(labels(cellLight), labels(cellPage)),
            'cell-zoomed image labels ' + labels(cellLight).join(',') + ' vs shown ' + labels(cellPage).join(','));

        // A plot drawn without the host theme is its own view's image, at 2x.
        const [nw, nh] = drawn('ie-none');
        const none = await decode(await AoV.plotImageURL('ie-none', 'png'));
        check(none.w === 2 * nw && none.h === 2 * nh, 'theme none size ' + none.w + 'x' + none.h);
        check(same(at(none, 1, 1), [255, 255, 255]), 'theme none background ' + JSON.stringify(at(none, 1, 1)));

        // The page's look stays in the light image: its font and category
        // colours, with a light-dark() colour taking its light side.
        const lookPage = await svgOf('ie-look', {theme: 'page'}), lookLight = await svgOf('ie-look');
        check(lookPage.text.includes('rgb(4, 5, 6)') && !lookPage.text.includes('rgb(1, 2, 3)'),
            'page look image: light-dark() not dark (control)');
        check(lookLight.text.includes('rgb(1, 2, 3)') && !lookLight.text.includes('rgb(4, 5, 6)'),
            'light look image: light-dark() not light');
        check(lookPage.text.includes('rgb(192, 255, 238)') && lookLight.text.includes('rgb(192, 255, 238)'),
            'look image lacks the second category colour');
        check(lookPage.text.includes('Courier New') && lookLight.text.includes('Courier New'), 'look image lacks the look font');
        check(textFills(lookLight).every(f => f === 'rgba(0,0,0,1)'), 'light look image text ' + textFills(lookLight));

        // Wrong options are refused, not guessed.
        await rejects(AoV.plotImageURL('ie-caption', 'png', {theme: 'dark'}), /theme must be 'light' or 'page'/, 'theme dark');
        await rejects(AoV.plotImageURL('ie-caption', 'png', {scale: 0}), /scale must be a positive number/, 'scale 0');
        await rejects(AoV.plotImageURL('ie-caption', 'png', {scale: 'big'}), /scale must be a positive number/, 'scale big');
        await rejects(AoV.plotImageURL('ie-missing', 'png'), /no view for ie-missing/, 'missing plot');

        // downloadPlotImage passes its options on and saves under the given name.
        const calls = [], saved = [], url = AoV.plotImageURL, click = HTMLAnchorElement.prototype.click;
        AoV.plotImageURL = function () { calls.push([...arguments]); return Promise.resolve('data:,'); };
        HTMLAnchorElement.prototype.click = function () { saved.push(this.download); };
        try {
            await AoV.downloadPlotImage('ie-caption', 'PNG', 'figure', {scale: 3, theme: 'page'});
            await AoV.downloadPlotImage('ie-caption', 'svg');
        } finally { AoV.plotImageURL = url; HTMLAnchorElement.prototype.click = click; }
        check(same(calls, [['ie-caption', 'png', {scale: 3, theme: 'page'}], ['ie-caption', 'svg', undefined]]),
            'download calls ' + JSON.stringify(calls));
        check(same(saved, ['figure.png', 'ie-caption.svg']), 'saved names ' + JSON.stringify(saved));

        // Settled zoom/selection export without replaying transient gestures
        // (decision 1dkq6sw): test both log and linear scales before any press,
        // after wheel zoom, after drag pan, after legend click, and after reset
        // for PNG and SVG downloads, requiring zero renderer errors.
        const errsSince = n => (window.__ieConsoleErrors || []).slice(n);
        const pointCoords = svg => [...svg.doc.querySelectorAll('[aria-roledescription="point"]')]
            .map(p => (p.getAttribute('transform') || '') + '|' + (p.getAttribute('opacity') || '') + '|' + (p.getAttribute('fill-opacity') || ''));
        function canvasCenter(id, view) {
            const canvas = document.querySelector('#' + id + ' canvas');
            const r = canvas.getBoundingClientRect(), o = view.origin(), p = view.padding();
            return {canvas, cx: r.left + o[0] + p.left + view.width() / 2, cy: r.top + o[1] + p.top + view.height() / 2};
        }
        async function checkCleanExports(id, tag, expectedPoints, matchDrawnSize) {
            const n0 = (window.__ieConsoleErrors || []).length;
            const liveView = AoV.views[id];
            const domBefore = [liveView.scale('x').domain(), liveView.scale('y').domain()];
            const pageSvg = await svgOf(id, {theme: 'page'});
            const lightSvg = await svgOf(id);
            const lightPng = await decode(await AoV.plotImageURL(id, 'png'));
            const errs = errsSince(n0);
            check(errs.length === 0, tag + ': renderer errors during download: ' + JSON.stringify(errs));
            check(same(labels(lightSvg).sort(), labels(pageSvg).sort()),
                tag + ': light vs page labels ' + JSON.stringify(labels(lightSvg)) + ' vs ' + JSON.stringify(labels(pageSvg)));
            check(same(pointCoords(lightSvg), pointCoords(pageSvg)),
                tag + ': light vs page point positions/opacity differ');
            if (expectedPoints !== undefined) check(points(lightSvg) === expectedPoints, tag + ': point count ' + points(lightSvg));
            const sw = Number(lightSvg.doc.documentElement.getAttribute('width'));
            const sh = Number(lightSvg.doc.documentElement.getAttribute('height'));
            check(lightPng.w === 2 * sw && lightPng.h === 2 * sh,
                tag + ': png size ' + lightPng.w + 'x' + lightPng.h + ' vs 2x light svg ' + (2 * sw) + 'x' + (2 * sh));
            if (matchDrawnSize) {
                const [cw, ch] = drawn(id);
                check(lightPng.w === 2 * cw && lightPng.h === 2 * ch,
                    tag + ': png size ' + lightPng.w + 'x' + lightPng.h + ' vs 2x drawn ' + (2 * cw) + 'x' + (2 * ch));
            }
            check(same([liveView.scale('x').domain(), liveView.scale('y').domain()], domBefore),
                tag + ': export changed live scale domains');
            return {pageSvg, lightSvg};
        }
        for (const [id, kind] of [['ie-log', 'log'], ['ie-lin', 'linear']]) {
            const v = await ready(id);
            const initDomain = [v.scale('x').domain(), v.scale('y').domain()];
            // 1. Fresh plot before any pointer press (both PNG and SVG).
            await checkCleanExports(id, kind + ' fresh', 8, true);

            // 2. Wheel zoom only (no pointerdown press).
            const {canvas, cx, cy} = canvasCenter(id, v);
            const pt = {bubbles: true, cancelable: true, pointerId: 1, isPrimary: true, pointerType: 'mouse', clientX: cx, clientY: cy};
            canvas.dispatchEvent(new PointerEvent('pointermove', pt));
            canvas.dispatchEvent(new MouseEvent('mousemove', pt));
            canvas.dispatchEvent(new WheelEvent('wheel', Object.assign({deltaY: -240, deltaMode: 0}, pt)));
            await pause(); await v.runAsync();
            check(!same(v.scale('x').domain(), initDomain[0]), kind + ' wheel did not change live x domain (control)');
            await checkCleanExports(id, kind + ' wheel', undefined, false);

            // 3. Drag pan (pointerdown -> window pointermove -> pointerup).
            const beforeDrag = v.scale('x').domain();
            canvas.dispatchEvent(new PointerEvent('pointerdown', Object.assign({button: 0, buttons: 1}, pt)));
            window.dispatchEvent(new PointerEvent('pointermove', Object.assign({}, pt, {buttons: 1, clientX: cx + 45, clientY: cy - 25})));
            window.dispatchEvent(new PointerEvent('pointerup', Object.assign({}, pt, {button: 0, buttons: 0, clientX: cx + 45, clientY: cy - 25})));
            await pause(); await v.runAsync();
            check(!same(v.scale('x').domain(), beforeDrag), kind + ' drag did not pan live x domain (control)');
            await checkCleanExports(id, kind + ' drag', undefined, false);

            // 4. Legend click beside active zoom.
            v.signal('legend_selection_g_legend', 'A');
            await v.runAsync();
            check(v.data('legend_selection_store').length === 1, kind + ' legend selection not applied (control)');
            const {lightSvg: legSvg} = await checkCleanExports(id, kind + ' legend', undefined, false);
            check(looks(legSvg) === 2, kind + ' legend selection opacity not shown in light SVG: ' + looks(legSvg));

            // 5. Double-click reset: must return to initial domain without replaying old drag/wheel.
            canvas.dispatchEvent(new MouseEvent('dblclick', pt));
            await pause(); await v.runAsync();
            check(same(v.scale('x').domain(), initDomain[0]), kind + ' dblclick did not reset live x domain (control)');
            const {lightSvg: resetSvg} = await checkCleanExports(id, kind + ' reset', 8, true);
            check(looks(resetSvg) === 2, kind + ' reset lost legend selection opacity: ' + looks(resetSvg));
        }

        // Stacked vconcat panels (log + linear) and user signal ending in _translate_delta.
        const stackView = await ready('ie-stack');
        const stackErr0 = (window.__ieConsoleErrors || []).length;
        const stackFreshPage = await svgOf('ie-stack', {theme: 'page'}), stackFreshLight = await svgOf('ie-stack');
        check(errsSince(stackErr0).length === 0, 'vconcat fresh errors: ' + JSON.stringify(errsSince(stackErr0)));
        check(same(labels(stackFreshLight).sort(), labels(stackFreshPage).sort()), 'vconcat fresh labels differ');
        stackView.signal('grid_p1_x', [2, 20]).signal('grid_p1_y', [2, 32]);
        await stackView.runAsync();
        const stackErr1 = (window.__ieConsoleErrors || []).length;
        const stackZoomPage = await svgOf('ie-stack', {theme: 'page'}), stackZoomLight = await svgOf('ie-stack');
        check(errsSince(stackErr1).length === 0, 'vconcat zoomed errors: ' + JSON.stringify(errsSince(stackErr1)));
        check(!same(labels(stackZoomPage), labels(stackFreshPage)), 'vconcat zoom changed no label (control)');
        check(same(labels(stackZoomLight).sort(), labels(stackZoomPage).sort()),
            'vconcat zoomed labels ' + JSON.stringify(labels(stackZoomLight)) + ' vs ' + JSON.stringify(labels(stackZoomPage)));

        // A user signal whose name ends in `_translate_delta` is not filtered out.
        const userView = await ready('ie-user-sig');
        const userVg = AoV._results['ie-user-sig'].vgSpec;
        const userSkip = AoV._exportGestureSignals(userVg);
        check(!userSkip.top.custom_translate_delta && !userSkip.sub.custom_translate_delta,
            'user signal custom_translate_delta wrongly treated as generated gesture');
        check(!!userSkip.top.grid_translate_delta && !!userSkip.top.grid_zoom_delta,
            'selection gesture signals not identified on ie-user-sig');
        userView.signal('custom_translate_delta', 42);
        await userView.runAsync();
        const userErr0 = (window.__ieConsoleErrors || []).length;
        await AoV.plotImageURL('ie-user-sig', 'svg');
        check(errsSince(userErr0).length === 0, 'user-sig export errors: ' + JSON.stringify(errsSince(userErr0)));

        // On a light page the image is the shown view's, on the page background, at 2x.
        const before = {...AoV.views};
        document.documentElement.dataset.theme = 'light';
        AoV.refreshTheme();
        const lightView = await ready('ie-caption', before['ie-caption']);
        const [lw, lh] = drawn('ie-caption');
        const light = await decode(await AoV.plotImageURL('ie-caption', 'png'));
        check(light.w === 2 * lw && light.h === 2 * lh, 'light page png size ' + light.w + 'x' + light.h);
        check(same(at(light, 1, 1), PAGE_LIGHT), 'light page png background ' + JSON.stringify(at(light, 1, 1)));
        const lightSvg = await svgOf('ie-caption');
        check(textFills(lightSvg).every(f => f === TEXT_LIGHT), 'light page svg text ' + textFills(lightSvg));
        check(lightSvg.text.includes('rgb(250,248,240)'), 'light page svg lacks the page background');
        check(lightView.background() === 'transparent', 'light page export left the live background ' + lightView.background());
        // Total console errors across the entire dark-page export suite must be zero.
        check((window.__ieConsoleErrors || []).length === 0,
            'unexpected console.error during image exports: ' + JSON.stringify(window.__ieConsoleErrors));
    } catch (err) {
        failures.push('driver error: ' + (err && err.stack || err));
    }
    const pre = document.createElement('pre');
    pre.id = 'image-export-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
