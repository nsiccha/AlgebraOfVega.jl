// Host-theme browser checks: plots draw their chrome in the page's text colour
// on a transparent background, keep their mark colours, and re-embed (keeping
// reader state) when the page switches theme.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    const fixture = window.AOV_FIXTURE;
    const send = name => (0, eval)(fixture.updates[name]);
    const LIGHT = 'rgba(30,40,50,1)', DARK = 'rgba(200,210,220,1)';
    const LIGHT_BG = 'rgba(250,250,250,1)', DARK_BG = 'rgba(20,24,31,1)';
    const themed = ['theme-picker', 'theme-live', 'theme-authored', 'theme-ink', 'theme-line-ink', 'theme-point-ink', 'theme-line-black',
        'theme-bars-ink', 'theme-box-ink', 'theme-bars-black', 'theme-geo-stroke-ink', 'theme-line-stroke-ink', 'theme-point-fill-ink',
        'theme-cats', 'theme-tableau', 'theme-histogram', 'theme-ribbon', 'theme-cats-look',
        'theme-marker-legend', 'theme-unfilled-marker', 'theme-dash-legend', 'theme-size-legend', 'theme-opacity-legend',
        'theme-cond-marker', 'theme-cond-unfilled', 'theme-cond-size-opacity', 'theme-cond-lines',
        'theme-black-marker', 'theme-legend-authored-fill', 'theme-legend-authored-stroke', 'theme-line-circle'];
    const unthemed = ['theme-none', 'theme-marker-none', 'theme-cond-marker-none'];
    async function ready(id, previous) {
        for (let i = 0; i < 300; i++) {
            const view = AoV.views[id];
            if (view && view !== previous && !AoV._inFlight[id]) return view;
            await pause();
        }
        throw new Error(id + ': embed did not complete');
    }
    function walkItems(root, predicate) {
        const out = [];
        (function walk(item) {
            if (predicate(item)) out.push(item);
            (item.items || []).forEach(walk);
        })(root);
        return out;
    }
    const items = (view, predicate) => walkItems(view.scenegraph().root, predicate);
    function legendEntries(view) {
        const out = {};
        items(view, i => i.mark?.role === 'legend').forEach(lg => {
            const labels = walkItems(lg, i => i.mark?.role === 'legend-label').map(i => i.text);
            const syms = walkItems(lg, i => i.mark?.role === 'legend-symbol');
            labels.forEach((lbl, k) => {
                const s = syms[k];
                if (s) out[lbl] = {shape: s.shape, fill: s.fill, stroke: s.stroke};
            });
        });
        return out;
    }
    // Non-colour legends beside a colour mapping follow the host ink; colour
    // legends, literal mark colours, authored legend colours and `theme=:none`
    // keep theirs (snag `marker-only-lege-f315131b`).
    function neutralLegends(views, ink, surface, label) {
        const m = legendEntries(views['theme-marker-legend']);
        check(m['Closed form']?.fill === '#338ced' && m['Refined']?.fill === '#00a888' &&
            m['Closed form']?.stroke === surface && m['Refined']?.stroke === surface,
            label + ': marker figure colour legend ' + JSON.stringify(m));
        check(m['Day 39']?.shape === 'circle' && m['Day 39']?.fill === ink && m['Day 39']?.stroke === surface &&
            m['Day 48']?.shape === 'diamond' && m['Day 48']?.fill === ink && m['Day 48']?.stroke === surface,
            label + ': marker legend symbols ' + JSON.stringify(m));
        const u = legendEntries(views['theme-unfilled-marker']);
        check(u['Closed form']?.fill === 'transparent' && u['Closed form']?.stroke === '#338ced' &&
            u['Day 39']?.fill === 'transparent' && u['Day 39']?.stroke === ink &&
            u['Day 48']?.fill === 'transparent' && u['Day 48']?.stroke === ink,
            label + ': unfilled marker legend ' + JSON.stringify(u));
        const d = legendEntries(views['theme-dash-legend']);
        check(d['Closed form']?.shape === 'stroke' && d['Closed form']?.fill === 'transparent' && d['Closed form']?.stroke === '#338ced' &&
            d['Day 39']?.shape === 'stroke' && d['Day 39']?.fill === 'transparent' && d['Day 39']?.stroke === ink &&
            d['Day 48']?.shape === 'stroke' && d['Day 48']?.fill === 'transparent' && d['Day 48']?.stroke === ink,
            label + ': dash legend ' + JSON.stringify(d));
        const sz = legendEntries(views['theme-size-legend']);
        const sizeEntries = Object.entries(sz).filter(([k]) => k !== 'Closed form' && k !== 'Refined');
        check(sz['Closed form']?.fill === '#338ced' && sizeEntries.length >= 2 &&
            sizeEntries.every(([, v]) => v.fill === ink),
            label + ': size legend ' + JSON.stringify(sz));
        const op = legendEntries(views['theme-opacity-legend']);
        const opacityEntries = Object.entries(op).filter(([k]) => k !== 'Closed form' && k !== 'Refined');
        check(op['Closed form']?.fill === '#338ced' && opacityEntries.length >= 2 &&
            opacityEntries.every(([, v]) => v.fill === ink),
            label + ': opacity legend ' + JSON.stringify(op));
        const cm = legendEntries(views['theme-cond-marker']);
        check(cm['Day 39']?.shape === 'circle' && cm['Day 39']?.fill === ink &&
            cm['Day 48']?.shape === 'diamond' && cm['Day 48']?.fill === ink,
            label + ': conditional color leaked into marker legend ' + JSON.stringify(cm));
        const cmMarks = dataItems(views['theme-cond-marker'], 'symbol').map(i => i.fill);
        check(cmMarks.includes('red') && cmMarks.includes('green') && cmMarks.includes('transparent'),
            label + ': conditional color data marks lost clip/nan paint ' + JSON.stringify(cmMarks));
        const cmn = legendEntries(views['theme-cond-marker-none']);
        check(cmn['Day 39']?.fill === 'black' && cmn['Day 48']?.fill === 'black',
            label + ': theme none conditional marker legend ' + JSON.stringify(cmn));
        const cu = legendEntries(views['theme-cond-unfilled']);
        check(cu['Day 39']?.fill === 'transparent' && cu['Day 39']?.stroke === ink &&
            cu['Day 48']?.fill === 'transparent' && cu['Day 48']?.stroke === ink,
            label + ': conditional color leaked into unfilled marker legend ' + JSON.stringify(cu));
        const cso = legendEntries(views['theme-cond-size-opacity']);
        const csoEntries = Object.entries(cso);
        check(csoEntries.length >= 4 && csoEntries.every(([, v]) => v.fill === ink),
            label + ': conditional color leaked into size/opacity legends ' + JSON.stringify(cso));
        const cl = legendEntries(views['theme-cond-lines']);
        const clEntries = Object.entries(cl);
        check(cl['Day 39']?.stroke === ink && cl['Day 48']?.stroke === ink &&
            clEntries.length >= 4 && clEntries.every(([, v]) => v.stroke === ink),
            label + ': conditional color leaked into line dash/width legends ' + JSON.stringify(cl));
        const blk = legendEntries(views['theme-black-marker']);
        check(blk['Day 39']?.fill === 'black' && blk['Day 48']?.fill === 'black',
            label + ': literal black marker legend changed ' + JSON.stringify(blk));
        const af = legendEntries(views['theme-legend-authored-fill']);
        check(af['Day 39']?.fill === '#aa00bb' && af['Day 48']?.fill === '#aa00bb',
            label + ': authored symbolBaseFillColor overridden ' + JSON.stringify(af));
        const as = legendEntries(views['theme-legend-authored-stroke']);
        check(as['Day 39']?.fill === 'transparent' && as['Day 39']?.stroke === '#00aa88' &&
            as['Day 48']?.fill === 'transparent' && as['Day 48']?.stroke === '#00aa88',
            label + ': authored symbolBaseStrokeColor overridden ' + JSON.stringify(as));
        const lc = legendEntries(views['theme-line-circle']);
        check(lc['Closed form']?.shape === 'circle' && lc['Closed form']?.fill === 'transparent' && lc['Closed form']?.stroke === '#338ced' &&
            lc['Refined']?.shape === 'circle' && lc['Refined']?.fill === 'transparent' && lc['Refined']?.stroke === '#00a888',
            label + ': line circle legend took a fill ' + JSON.stringify(lc));
        const mn = legendEntries(views['theme-marker-none']);
        check(mn['Day 39']?.fill === 'black' && mn['Day 48']?.fill === 'black',
            label + ': theme none marker legend changed ' + JSON.stringify(mn));
    }
    const role = (view, r) => items(view, i => i.mark?.role === r && i.mark?.marktype === 'text');
    const fills = (view, r) => [...new Set(role(view, r).map(i => i.fill))];
    const rules = view => items(view, i => i.mark?.marktype === 'rule' && i.datum && i.datum.state !== undefined);
    const inkRules = view => items(view, i => i.mark?.marktype === 'rule' && i.datum && i.datum.lo_0_95_ !== undefined);
    const lineStrokes = view => items(view, i => i.mark?.marktype === 'line' && i.stroke !== undefined).map(i => i.stroke);
    const pointFills = view => items(view, i => i.mark?.marktype === 'symbol' && i.fill !== undefined).map(i => i.fill);
    const dataItems = (view, type) => items(view, i => i.mark?.marktype === type && i.mark?.role === 'mark' && i.datum);
    const ruleStrokes = view => dataItems(view, 'rule').map(i => i.stroke);
    const rectFills = view => [...new Set(dataItems(view, 'rect').map(i => i.fill))].sort();
    // Composite marks (errorbar, boxplot) with `color=:ink` draw every part in
    // the host ink, as a literal colour would; the boxplot median stays white.
    function compositeInk(views, ink, label) {
        const bars = ruleStrokes(views['theme-bars-ink']);
        check(bars.length === 3 && bars.every(c => c === ink), label + ': fixed ink Rangebars ' + JSON.stringify(bars));
        const box = ruleStrokes(views['theme-box-ink']);
        check(box.length > 0 && box.every(c => c === ink), label + ': fixed ink BoxPlot rules ' + JSON.stringify(box));
        check(JSON.stringify(rectFills(views['theme-box-ink'])) === JSON.stringify([ink, 'white'].sort()),
            label + ': fixed ink BoxPlot box/median ' + JSON.stringify(rectFills(views['theme-box-ink'])));
        const black = ruleStrokes(views['theme-bars-black']);
        check(black.length === 3 && black.every(c => c === 'black'), label + ': fixed black Rangebars ' + JSON.stringify(black));
    }
    // `stroke=:ink` / `strokecolor=:ink` / `fill=:ink` paint that side in the
    // host ink and leave the other side as authored.
    function sideInk(views, ink, label) {
        const outline = dataItems(views['theme-geo-stroke-ink'], 'shape');
        check(outline.length === 1 && outline.every(i => i.stroke === ink && i.fill == null),
            label + ': ink geoshape outline ' + JSON.stringify(outline.map(i => [i.fill, i.stroke])));
        const line = lineStrokes(views['theme-line-stroke-ink']);
        check(line.length > 0 && line.every(c => c === ink), label + ': strokecolor ink line ' + JSON.stringify(line));
        const dots = dataItems(views['theme-point-fill-ink'], 'symbol');
        check(dots.length === 3 && dots.every(i => i.fill === ink && i.stroke === 'red'),
            label + ': fill ink points ' + JSON.stringify(dots.map(i => [i.fill, i.stroke])));
    }
    const legendLabels = view => role(view, 'legend-label').map(i => i.text).sort().join(',');
    const LIGHT_CATS = ['#4c78a8', '#d67400', '#b2182b'];
    const DARK_CATS = ['#4893e2', '#f58518', '#e45756'];
    const paints = (view, type, field) => {
        const by = {};
        dataItems(view, type).filter(i => i.datum[field] !== undefined).forEach(i => {
            const p = i.fill != null && i.fill !== 'transparent' ? i.fill : i.stroke;
            (by[i.datum[field]] = by[i.datum[field]] || new Set()).add(p);
        });
        return Object.fromEntries(Object.entries(by).map(([k, s]) => [k, [...s].sort().join('|')]));
    };
    function defaults(views, dark, label) {
        const [first, second, third] = dark ? DARK_CATS : LIGHT_CATS;
        const cats = paints(views['theme-cats'], 'symbol', 'cat');
        check(JSON.stringify(cats) === JSON.stringify({a: first, b: second, c: third}),
            label + ': default categories ' + JSON.stringify(cats));
        const tableau = paints(views['theme-tableau'], 'symbol', 'cat');
        check(JSON.stringify(tableau) === JSON.stringify({a: '#4c78a8', b: '#f58518', c: '#e45756'}),
            label + ': explicit tableau10 changed ' + JSON.stringify(tableau));
        const histogram = views['theme-histogram'];
        const bars = paints(histogram, 'rect', 'g'), legend = legendEntries(histogram);
        check(bars.a === first && bars.b === second && legend.a?.fill === first && legend.b?.fill === second,
            label + ': histogram groups ' + JSON.stringify({bars, legend}));
        for (const type of ['line', 'area']) {
            const ribbon = paints(views['theme-ribbon'], type, 'scenario');
            check(JSON.stringify(ribbon) === JSON.stringify({Daily: first, 'Twice daily': second}),
                label + ': ribbon ' + type + ' ' + JSON.stringify(ribbon));
        }
        const swatches = items(views['theme-ribbon'], i => i.mark?.role === 'legend-symbol').map(i => i.fill);
        check(JSON.stringify(swatches) === JSON.stringify([first, second]), label + ': ribbon legend ' + JSON.stringify(swatches));
        const plain = dataItems(views['theme-authored'], 'symbol').map(i => i.fill);
        check(plain.length === 3 && plain.every(c => c === first), label + ': default mark colour ' + JSON.stringify(plain));
        const look = paints(views['theme-cats-look'], 'symbol', 'cat');
        check(JSON.stringify(look) === JSON.stringify({a: 'rgb(10, 20, 30)', b: 'rgb(40, 50, 60)', c: 'rgb(70, 80, 90)'}),
            label + ': page palette ' + JSON.stringify(look));
        const cfg = AoV.hostThemeConfig(document.getElementById('theme-cats'));
        const expected = [first, second, third, ...vega.scheme('tableau10').slice(3)];
        check(cfg.range?.category.join() === expected.join() && (dark ? cfg.mark?.color === first : !('mark' in cfg)),
            label + ': host defaults ' + JSON.stringify([cfg.range, cfg.mark]));
    }

    function chrome(id, view, text, label) {
        const axis = fills(view, 'axis-label');
        check(axis.length === 1 && axis[0] === text, label + ' ' + id + ': axis labels ' + JSON.stringify(axis) + ', expected ' + text);
        const titles = fills(view, 'axis-title');
        check(titles.length >= 1 && titles.every(f => f === text), label + ' ' + id + ': axis titles ' + JSON.stringify(titles));
        check(view.background() === 'transparent', label + ' ' + id + ': background ' + view.background());
    }
    function palette(view, label) {
        const byState = {};
        rules(view).forEach(r => { byState[r.datum.state] = r.stroke; });
        check(byState.passed === fixture.palette[0] && byState.failed === fixture.palette[1],
            label + ': semantic palette changed: ' + JSON.stringify(byState));
    }
    async function pixel(url, x, y) {
        const img = new Image();
        await new Promise((resolve, reject) => { img.onload = resolve; img.onerror = reject; img.src = url; });
        const c = document.createElement('canvas');
        c.width = img.width; c.height = img.height;
        const ctx = c.getContext('2d');
        ctx.drawImage(img, 0, 0);
        return [...ctx.getImageData(x, y, 1, 1).data];
    }
    async function switchTheme(dark) {
        const before = {};
        Object.keys(AoV.views).forEach(id => { before[id] = AoV.views[id]; });
        if (dark) document.documentElement.setAttribute('data-theme', 'dark');
        else document.documentElement.removeAttribute('data-theme');
        const after = {};
        for (const id of themed) after[id] = await ready(id, before[id]);
        for (let i = 0; i < 60; i++) await pause();
        for (const id of unthemed) {
            after[id] = AoV.views[id];
            check(after[id] === before[id], id + ': re-embedded on a theme switch');
        }
        return after;
    }

    try {
        let views = {};
        for (const id of [...themed, ...unthemed]) views[id] = await ready(id);

        // Light page.
        chrome('theme-picker', views['theme-picker'], LIGHT, 'light');
        // (theme-live starts empty: no tick labels until its rows stream in)
        check(fills(views['theme-live'], 'axis-title').join() === LIGHT, 'light theme-live: axis titles');
        chrome('theme-ink', views['theme-ink'], LIGHT, 'light');
        check(fills(views['theme-picker'], 'legend-label')[0] === LIGHT, 'light: legend labels not host-coloured');
        palette(views['theme-picker'], 'light');
        check(legendLabels(views['theme-picker']) === 'failed,passed', 'light: legend ' + legendLabels(views['theme-picker']));
        const ink = inkRules(views['theme-ink']);
        check(ink.length > 0 && ink.every(r => r.stroke === LIGHT), 'light: aov-ink rules ' + JSON.stringify(ink.map(r => r.stroke)));
        check(lineStrokes(views['theme-line-ink']).length > 0 && lineStrokes(views['theme-line-ink']).every(c => c === LIGHT),
            'light: fixed ink line ' + JSON.stringify(lineStrokes(views['theme-line-ink'])));
        check(pointFills(views['theme-point-ink']).length > 0 && pointFills(views['theme-point-ink']).every(c => c === LIGHT),
            'light: fixed ink points ' + JSON.stringify(pointFills(views['theme-point-ink'])));
        check(lineStrokes(views['theme-line-black']).length > 0 && lineStrokes(views['theme-line-black']).every(c => c === 'black'),
            'light: fixed black line ' + JSON.stringify(lineStrokes(views['theme-line-black'])));
        compositeInk(views, LIGHT, 'light');
        sideInk(views, LIGHT, 'light');
        defaults(views, false, 'light');
        neutralLegends(views, LIGHT, LIGHT_BG, 'light');
        // A colour remap leaves a fixed-ink composite alone: its ink sits on the parts.
        check(AoV._fixedMarkColor({mark: {type: 'errorbar', rule: {style: ['errorbar-rule', 'aov-ink']}}}),
            'fixed ink errorbar not recognised as fixed colour');
        check(!AoV._fixedMarkColor({mark: {type: 'errorbar', rule: {style: ['errorbar-rule']}}}),
            'unstyled errorbar recognised as fixed colour');
        // Authored config wins key by key: axis labels stay red, titles follow the host.
        check(fills(views['theme-authored'], 'axis-label').join() === '#ff0000', 'authored axis labelColor overridden: ' +
            JSON.stringify(fills(views['theme-authored'], 'axis-label')));
        check(fills(views['theme-authored'], 'axis-title').join() === LIGHT, 'authored: titles not host-coloured');
        // theme none: Vega defaults.
        check(views['theme-none'].background() === 'white', 'theme none: background ' + views['theme-none'].background());
        check(!fills(views['theme-none'], 'axis-label').includes(LIGHT), 'theme none: axis labels took the host colour');
        check(!('theme-none' in AoV._themeKeys), 'theme none: recorded as themed');
        // A page left on the browser's default font keeps Vega's sans-serif
        // (a page that sets a font is test/host_look.js).
        check(!('font' in AoV.hostThemeConfig(document.getElementById('theme-live'))), 'default page font taken: ' +
            AoV.hostThemeConfig(document.getElementById('theme-live')).font);
        const labelFonts = [...new Set(role(views['theme-picker'], 'axis-label').map(i => i.font))];
        check(!labelFonts.some(f => /Times/.test(f || '')), 'axis labels in the browser default font ' + JSON.stringify(labelFonts));

        // No change, no re-embed.
        // More plot fixtures can leave a prior resize/fit callback queued;
        // measure refreshTheme only after that initial layout has settled.
        await new Promise(resolve => setTimeout(resolve, 500));
        views['theme-picker'] = await ready('theme-picker');
        AoV.refreshTheme();
        for (let i = 0; i < 30; i++) await pause();
        check(AoV.views['theme-picker'] === views['theme-picker'], 'refreshTheme re-embedded an unchanged plot');

        // Reader state before the switch: streamed rows and a picker remap.
        send('append');
        for (let i = 0; i < 30; i++) await pause();
        check(AoV.views['theme-live'].data('source_0').length === 3, 'live: appended rows not drawn');
        chrome('theme-live', await ready('theme-live'), LIGHT, 'light streamed');
        const pickerBefore = AoV.views['theme-picker'];
        AoV.remapEncoding('theme-picker', {color: 'group'});
        views['theme-picker'] = await ready('theme-picker', pickerBefore);
        check(legendLabels(views['theme-picker']) === 'g1,g2', 'remap: legend ' + legendLabels(views['theme-picker']));

        // Dark page.
        views = await switchTheme(true);
        for (const id of ['theme-picker', 'theme-live', 'theme-ink']) chrome(id, views[id], DARK, 'dark');
        check(fills(views['theme-picker'], 'legend-label')[0] === DARK, 'dark: legend labels not host-coloured');
        check(legendLabels(views['theme-picker']) === 'g1,g2', 'dark: picker assignment lost: ' + legendLabels(views['theme-picker']));
        check(views['theme-live'].data('source_0').length === 3, 'dark: streamed rows lost');
        check(inkRules(views['theme-ink']).every(r => r.stroke === DARK), 'dark: aov-ink rules not host-coloured');
        check(lineStrokes(views['theme-line-ink']).length > 0 && lineStrokes(views['theme-line-ink']).every(c => c === DARK),
            'dark: fixed ink line ' + JSON.stringify(lineStrokes(views['theme-line-ink'])));
        check(pointFills(views['theme-point-ink']).length > 0 && pointFills(views['theme-point-ink']).every(c => c === DARK),
            'dark: fixed ink points ' + JSON.stringify(pointFills(views['theme-point-ink'])));
        check(lineStrokes(views['theme-line-black']).length > 0 && lineStrokes(views['theme-line-black']).every(c => c === 'black'),
            'dark: fixed black line changed ' + JSON.stringify(lineStrokes(views['theme-line-black'])));
        compositeInk(views, DARK, 'dark');
        sideInk(views, DARK, 'dark');
        defaults(views, true, 'dark');
        neutralLegends(views, DARK, DARK_BG, 'dark');
        // Back to the authored colour field: the palette survives the theme.
        const remapped = AoV.views['theme-picker'];
        AoV.remapEncoding('theme-picker', {color: 'state'});
        views['theme-picker'] = await ready('theme-picker', remapped);
        palette(views['theme-picker'], 'dark');
        chrome('theme-picker', views['theme-picker'], DARK, 'dark remap');
        check(fills(views['theme-authored'], 'axis-label').join() === '#ff0000', 'dark: authored axis labelColor overridden');
        check(fills(views['theme-authored'], 'axis-title').join() === DARK, 'dark: authored titles not host-coloured');
        check(!fills(views['theme-none'], 'axis-label').includes(DARK), 'dark: theme none took the host colour');

        // Exports in the page's colours: themed images are painted on the host
        // background, the live view goes back to transparent; an unthemed one
        // keeps Vega's white. By default a dark page's image is light
        // (test/image_export.js).
        const png = await AoV.plotImageURL('theme-picker', 'png', {theme: 'page'});
        check(JSON.stringify((await pixel(png, 1, 1)).slice(0, 3)) === '[20,24,31]', 'png export background ' +
            JSON.stringify(await pixel(png, 1, 1)));
        check(views['theme-picker'].background() === 'transparent', 'export left the live background opaque');
        const lightPng = await AoV.plotImageURL('theme-picker', 'png');
        check(JSON.stringify((await pixel(lightPng, 1, 1)).slice(0, 3)) === '[255,255,255]', 'default png export background ' +
            JSON.stringify(await pixel(lightPng, 1, 1)));
        const svg = await AoV.plotImageURL('theme-picker', 'svg', {theme: 'page'});
        const svgText = await (await fetch(svg)).text();
        check(svgText.includes('rgb(20,24,31)') && svgText.includes(DARK),
            'svg export lacks host background or text colour: ' + svgText.slice(0, 400));
        const inkSvg = await AoV.plotImageURL('theme-line-ink', 'svg', {theme: 'page'});
        const inkSvgText = await (await fetch(inkSvg)).text();
        check(inkSvgText.includes('rgb(20,24,31)') && inkSvgText.includes(DARK),
            'ink line SVG export lacks dark background or ink');
        // Marker legend in SVG downloads: page theme draws light ink on dark,
        // default light export draws black on white.
        const markerSvgFills = text => {
            const doc = new DOMParser().parseFromString(text, 'image/svg+xml');
            return [...doc.querySelectorAll('.role-legend-symbol path')].map(p => p.getAttribute('fill'));
        };
        const lightCats = markerSvgFills(await (await fetch(await AoV.plotImageURL('theme-cats', 'svg'))).text());
        check(lightCats.join() === LIGHT_CATS.join(), 'default download category colours ' + JSON.stringify(lightCats));
        const markerPageFills = markerSvgFills(await (await fetch(await AoV.plotImageURL('theme-marker-legend', 'svg', {theme: 'page'}))).text());
        check(markerPageFills.includes('#338ced') && markerPageFills.includes('#00a888') &&
            markerPageFills.filter(f => f === DARK).length === 2,
            'dark page SVG marker legend symbols ' + JSON.stringify(markerPageFills));
        const markerLightFills = markerSvgFills(await (await fetch(await AoV.plotImageURL('theme-marker-legend', 'svg'))).text());
        check(markerLightFills.includes('#338ced') && markerLightFills.includes('#00a888') &&
            markerLightFills.filter(f => f === 'rgba(0,0,0,1)').length === 2 && !markerLightFills.includes(DARK),
            'light default SVG marker legend symbols ' + JSON.stringify(markerLightFills));
        const plainPng = await AoV.plotImageURL('theme-none', 'png');
        check(JSON.stringify((await pixel(plainPng, 1, 1)).slice(0, 3)) === '[255,255,255]', 'theme none png background changed');

        // update_spec on a themed picker plot keeps the theme and the assignment.
        const beforeSpec = AoV.views['theme-picker'];
        send('spec');
        for (let i = 0; i < 60; i++) await pause();
        const afterSpec = await ready('theme-picker');
        chrome('theme-picker', afterSpec, DARK, 'update_spec');
        check(legendLabels(afterSpec) === 'failed,passed', 'update_spec: picker assignment lost: ' + legendLabels(afterSpec));
        palette(afterSpec, 'update_spec');
        check(Math.max(...AoV._plotData('theme-picker').map(r => r.__point__ || 0)) > 24, 'update_spec: data not refreshed');
        check(afterSpec === beforeSpec || afterSpec.background() === 'transparent', 'update_spec: background');

        // And back.
        views = await switchTheme(false);
        for (const id of ['theme-picker', 'theme-live', 'theme-ink']) chrome(id, views[id], LIGHT, 'back to light');
        compositeInk(views, LIGHT, 'back to light');
        sideInk(views, LIGHT, 'back to light');
        defaults(views, false, 'back to light');
        neutralLegends(views, LIGHT, LIGHT_BG, 'back to light');
        check(views['theme-live'].data('source_0').length === 3, 'light again: streamed rows lost');
        palette(views['theme-picker'], 'light again');

        // An element-level theme switch (a class on a wrapper) needs refreshTheme().
        const wrapper = document.getElementById('theme-live').parentElement;
        const liveBefore = AoV.views['theme-live'];
        wrapper.style.color = 'rgb(1,2,3)';
        AoV.refreshTheme();
        const liveAfter = await ready('theme-live', liveBefore);
        chrome('theme-live', liveAfter, 'rgba(1,2,3,1)', 'refreshTheme');

        // Disposal clears the per-plot theme state.
        AoV.dispose('theme-ink');
        check(!('theme-ink' in AoV._themeKeys) && !('theme-ink' in AoV._reembeds), 'dispose left theme state');
    } catch (error) {
        failures.push(error.stack || String(error));
    }
    const result = document.createElement('pre');
    result.id = 'aov-host-theme-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.append(result);
    document.title = failures.length ? 'FAIL' : 'PASS';
})();
