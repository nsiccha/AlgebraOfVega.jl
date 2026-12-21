// A figure's own "Show data" / "Show summary" tables are linked to it by
// hover. The tables are members of a link group, as HTMXObjects' tables are
// (`data-htmxo-link`, `data-htmxo-link-key`): HTMXObjects' table runtime
// announces a hovered row and lights the rows of the keys a member announces.
// A figure without `config(link=…)` has a group of its own, keyed by the row;
// one with a link puts its tables in that group, keyed by its column.
// Pointers are sent the way a browser does (see test/hover_highlight.js).
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const same = (got, want, message) => check(JSON.stringify(got) === JSON.stringify(want),
        message + ': ' + JSON.stringify(got) + ', not ' + JSON.stringify(want));
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms || 10));
    const settle = async () => { for (let i = 0; i < 6; i++) await pause(15); };
    async function ready(id) {
        for (let i = 0; i < 500; i++) {
            if (AoV.views && AoV.views[id] && !AoV._inFlight[id]) return AoV.views[id];
            await pause();
        }
        throw new Error(id + ': embed did not complete');
    }
    const links = [];
    document.addEventListener('htmxo:link', e => links.push(e.detail));

    // Scenegraph items matching `pred`, with their position in view
    // coordinates: a line point's own x and y (its bounds span the whole
    // path), the centre of any other item.
    function items(view, pred) {
        const out = [];
        (function walk(item, dx, dy) {
            if (item.mark && pred(item)) {
                const b = item.bounds, path = ['line', 'area', 'trail'].includes(item.mark.marktype);
                out.push({item, x: dx + (path ? item.x : (b.x1 + b.x2) / 2), y: dy + (path ? item.y : (b.y1 + b.y2) / 2)});
            }
            const gx = item.mark && item.mark.marktype === 'group' ? dx + (item.x || 0) : dx;
            const gy = item.mark && item.mark.marktype === 'group' ? dy + (item.y || 0) : dy;
            (item.items || []).forEach(child => walk(child, gx, gy));
        })(view.scenegraph().root, 0, 0);
        return out;
    }
    const markOf = (type, field) => item => item.mark.role === 'mark' && item.mark.marktype === type &&
        item.datum && item.datum[field] !== undefined;
    // The opacity each data mark of a kind is drawn with, by its row's `field`
    // (in `win`, this page or a saved card's frame).
    function opacities(id, type, field, win) {
        const out = {};
        items((win || window).AoV.views[id], markOf(type, field)).forEach(({item}) => {
            const v = Math.round((item.opacity === undefined ? 1 : item.opacity) * 1000) / 1000;
            (out[item.datum[field]] = out[item.datum[field]] || []).push(v);
        });
        Object.keys(out).forEach(k => { out[k] = Math.max(...out[k]); });
        return out;
    }
    function pointerAt(id, x, y) {
        const view = AoV.views[id];
        const canvas = document.querySelector('#' + id + ' canvas');
        const rect = canvas.getBoundingClientRect(), origin = view.origin(), pad = view.padding();
        const opts = {bubbles: true, cancelable: true, clientX: rect.left + origin[0] + pad.left + x,
            clientY: rect.top + origin[1] + pad.top + y, pointerId: 1, isPrimary: true, pointerType: 'mouse'};
        canvas.dispatchEvent(new PointerEvent('pointermove', opts));
        canvas.dispatchEvent(new MouseEvent('mousemove', opts));
    }
    function leave(id) {
        const canvas = document.querySelector('#' + id + ' canvas');
        canvas.dispatchEvent(new PointerEvent('pointerout', {bubbles: true, pointerId: 1, pointerType: 'mouse'}));
        canvas.dispatchEvent(new MouseEvent('mouseout', {bubbles: true}));
        document.getElementById(id).dispatchEvent(new PointerEvent('pointerleave', {pointerId: 1, pointerType: 'mouse'}));
    }
    // A pointer onto a table row and off it, as HTMXObjects' runtime hears it.
    const enterRow = tr => tr.cells[0].dispatchEvent(new PointerEvent('pointerover',
        {bubbles: true, pointerType: 'mouse', relatedTarget: null}));
    const leaveRow = tr => tr.cells[0].dispatchEvent(new PointerEvent('pointerout',
        {bubbles: true, pointerType: 'mouse', relatedTarget: null}));
    // Open a figure's data pane in `mode` ('raw' or 'pretty'); its body.
    async function open(id, mode) {
        const details = document.getElementById(id).closest('figure').querySelector('details.aov-data-preview');
        details.open = true;
        const button = details.querySelector('button[data-view="' + mode + '"]');
        if (button) AoV.toggleDataView(button, mode);
        const body = details.querySelector(mode === 'raw' ? '.aov-data-raw-body' : '.aov-data-pretty-body');
        for (let i = 0; i < 200 && !(body && body.querySelector('table')); i++) await pause();
        return body;
    }
    const bodyRows = table => [...table.tBodies[0].rows];
    const cellText = (tr, i) => tr.cells[i].textContent;
    const lit = table => bodyRows(table).filter(r => r.hasAttribute('data-htmxo-linked'));
    // The text of a column, for the lit rows of a table.
    const litText = (table, col) => lit(table).map(r => cellText(r, col));
    const box = id => {
        const b = document.querySelector('#' + id + ' .aov-readout');
        return b && b.style.display !== 'none' ? b.innerText.split('\n').map(s => s.trim()).filter(Boolean) : null;
    };

    try {
        for (const id of ['sd-scatter', 'sd-linked', 'sd-summary', 'sd-lines', 'sd-pages', 'sd-count', 'sd-map']) await ready(id);
        check(typeof window.htmxoLinkApply === 'function', 'HTMXObjects\' link runtime is not on the page');

        // --- a figure without a link group: its own group, keyed by the row ---
        let view = AoV.views['sd-scatter'];
        let body = await open('sd-scatter', 'raw');
        let table = body.querySelector('table');
        same(table.dataset.htmxoLink, 'aov:sd-scatter', 'the scatter\'s table group');
        const keys = bodyRows(table).map(r => r.dataset.htmxoLinkKey);
        check(keys.every(Boolean) && new Set(keys).size === 3, 'row keys ' + JSON.stringify(keys));
        const nameCol = [...table.tHead.rows[0].cells].map(c => c.textContent).indexOf('name');
        check(nameCol >= 0, 'no name column');
        const before = opacities('sd-scatter', 'symbol', 'name');
        // Hovering a row lights its point and dims the others.
        const rowB = bodyRows(table).find(r => cellText(r, nameCol) === 'b');
        links.length = 0;
        enterRow(rowB);
        await settle();
        same(links.map(l => [l.group, l.keys]), [['aov:sd-scatter', [rowB.dataset.htmxoLinkKey]]], 'a row announced');
        let op = opacities('sd-scatter', 'symbol', 'name');
        check(op.b === before.b && op.a < before.a && op.c < before.c, 'row b: opacities ' + JSON.stringify(op) +
            ', before ' + JSON.stringify(before));
        check(lit(table).length === 1 && lit(table)[0] === rowB, 'the hovered row is not lit alone');
        leaveRow(rowB);
        await settle();
        same(opacities('sd-scatter', 'symbol', 'name'), before, 'leaving the row restores the points');
        check(lit(table).length === 0, 'a row is still lit after the row was left');
        // Hovering a point lights its row.
        const pc = items(view, item => markOf('symbol', 'name')(item) && item.datum.name === 'c')[0];
        links.length = 0;
        pointerAt('sd-scatter', pc.x, pc.y);
        await settle();
        same(litText(table, nameCol), ['c'], 'hovering point c lights');
        check(links.some(l => l.group === 'aov:sd-scatter' && l.keys.length === 1), 'point c announced ' + JSON.stringify(links));
        // The hovered plot itself is not dimmed.
        same(opacities('sd-scatter', 'symbol', 'name'), before, 'the hovered plot dimmed itself');
        leave('sd-scatter');
        await settle();
        check(lit(table).length === 0, 'a row is still lit after the pointer left the plot');
        // Rows announced to another figure's group do nothing here.
        document.dispatchEvent(new CustomEvent('htmxo:link', {detail: {group: 'aov:sd-pages', key: keys[0], keys: [keys[0]], source: null}}));
        await settle();
        same(opacities('sd-scatter', 'symbol', 'name'), before, 'another figure\'s group dimmed this one');
        document.dispatchEvent(new CustomEvent('htmxo:link', {detail: {group: 'aov:sd-pages', key: null, keys: [], source: null}}));

        // --- a figure in a link group: its tables join that group, by its key ---
        body = await open('sd-linked', 'raw');
        table = body.querySelector('table');
        const pageTable = document.querySelector('#sd-page-table table');
        same(table.dataset.htmxoLink, 'probes', 'the linked figure\'s table group');
        same(bodyRows(table).map(r => r.dataset.htmxoLinkKey).sort(), ['072', '081', '095'], 'keyed by kenn');
        const kennCol = [...table.tHead.rows[0].cells].map(c => c.textContent).indexOf('kenn');
        const linkedBefore = opacities('sd-linked', 'symbol', 'kenn');
        // A "Show data" row lights its mark and the page's own table.
        const row081 = bodyRows(table).find(r => r.dataset.htmxoLinkKey === '081');
        enterRow(row081);
        await settle();
        op = opacities('sd-linked', 'symbol', 'kenn');
        check(op['081'] === linkedBefore['081'] && op['072'] < linkedBefore['072'], 'row 081: ' + JSON.stringify(op));
        same(lit(pageTable).map(r => r.dataset.htmxoLinkKey), ['081'], 'the page\'s table lights 081');
        leaveRow(row081);
        await settle();
        same(opacities('sd-linked', 'symbol', 'kenn'), linkedBefore, 'leaving row 081 restores the marks');
        // A mark lights both tables.
        const p095 = items(AoV.views['sd-linked'], item => markOf('symbol', 'kenn')(item) && item.datum.kenn === '095')[0];
        pointerAt('sd-linked', p095.x, p095.y);
        await settle();
        same(litText(table, kennCol), ['095'], 'mark 095 lights the Show data row');
        same(lit(pageTable).map(r => r.dataset.htmxoLinkKey), ['095'], 'mark 095 lights the page\'s row');
        leave('sd-linked');
        await settle();
        check(lit(table).length === 0 && lit(pageTable).length === 0, 'rows still lit after leaving the linked plot');
        // A row of the page's table lights the Show data row too.
        const pageRow = bodyRows(pageTable).find(r => r.dataset.htmxoLinkKey === '072');
        enterRow(pageRow);
        await settle();
        same(litText(table, kennCol), ['072'], 'the page\'s row 072 lights the Show data row');
        leaveRow(pageRow);
        await settle();

        // --- a summary: "Show summary" and "Show data" rows go with their marks ---
        body = await open('sd-summary', 'pretty');
        table = body.querySelector('table');
        same(table.dataset.htmxoLink, 'aov:sd-summary', 'the summary table group');
        const sumRows = bodyRows(table);
        same(sumRows.map(r => cellText(r, 0)), ['alpha', 'beta'], 'summary rows');
        check(sumRows.every(r => r.dataset.htmxoLinkKey), 'summary rows are keyed');
        const ruleBefore = opacities('sd-summary', 'rule', 'parameter');
        const pointBefore = opacities('sd-summary', 'symbol', 'parameter');
        enterRow(sumRows[1]);
        await settle();
        const rules = opacities('sd-summary', 'rule', 'parameter'), points = opacities('sd-summary', 'symbol', 'parameter');
        check(rules.beta === ruleBefore.beta && rules.alpha < ruleBefore.alpha, 'summary row beta: rules ' + JSON.stringify(rules));
        check(points.beta === pointBefore.beta && points.alpha < pointBefore.alpha, 'summary row beta: points ' + JSON.stringify(points));
        leaveRow(sumRows[1]);
        await settle();
        same(opacities('sd-summary', 'rule', 'parameter'), ruleBefore, 'leaving the summary row restores the rules');
        const alphaPoint = items(AoV.views['sd-summary'], item => markOf('symbol', 'parameter')(item) && item.datum.parameter === 'alpha')[0];
        pointerAt('sd-summary', alphaPoint.x, alphaPoint.y);
        await settle();
        same(litText(table, 0), ['alpha'], 'point alpha lights its summary row');
        const raw = await open('sd-summary', 'raw');
        const rawTable = raw.querySelector('table');
        same(rawTable.dataset.htmxoLink, 'aov:sd-summary', 'the raw table group');
        leave('sd-summary');
        await settle();
        pointerAt('sd-summary', alphaPoint.x, alphaPoint.y);
        await settle();
        same(lit(rawTable).length, 1, 'point alpha lights one raw row');
        leave('sd-summary');
        await settle();

        // --- a line: a row shows the readout at its x; the readout lights its rows ---
        body = await open('sd-lines', 'raw');
        table = body.querySelector('table');
        check(!!(AoV._readouts['sd-lines'] && AoV._readouts['sd-lines'].plan), 'the line has no readout');
        const tCol = [...table.tHead.rows[0].cells].map(c => c.textContent).indexOf('t');
        const lineBefore = opacities('sd-lines', 'line', 't');
        const row3 = bodyRows(table).find(r => cellText(r, tCol) === '3');
        enterRow(row3);
        await settle();
        const shown = box('sd-lines');
        check(!!shown && shown[0].indexOf('3') !== -1, 'row t=3 shows the readout ' + JSON.stringify(shown));
        same(opacities('sd-lines', 'line', 't'), lineBefore, 'a row dimmed the line');
        leaveRow(row3);
        await settle();
        same(box('sd-lines'), null, 'the readout stays after the row was left');
        const at2 = items(AoV.views['sd-lines'], item => markOf('line', 't')(item) && item.datum.t === 2)[0];
        pointerAt('sd-lines', at2.x + 2, at2.y);
        await settle();
        same(litText(table, tCol), ['2'], 'the readout at t=2 lights');
        leave('sd-lines');
        await settle();
        check(lit(table).length === 0, 'a row is still lit after the readout ended');

        // --- a long table: every page's rows are keyed and linked ---
        body = await open('sd-pages', 'raw');
        table = body.querySelector('table');
        same(table.dataset.htmxoLink, 'aov:sd-pages', 'the paged table group');
        check(bodyRows(table).length === 1000 && bodyRows(table).every(r => r.dataset.htmxoLinkKey), 'page 1 rows are keyed');
        body.querySelector('.aov-table-pager button[data-aov-page="next"]').click();
        await settle();
        table = body.querySelector('table');
        const page2 = bodyRows(table);
        check(page2.length === 200 && page2.every(r => r.dataset.htmxoLinkKey), 'page 2 rows are keyed: ' + page2.length);
        const xCol = [...table.tHead.rows[0].cells].map(c => c.textContent).indexOf('x');
        const target = page2[5], tx = +cellText(target, xCol), ty = +cellText(target, xCol + 1);
        enterRow(target);
        await settle();
        const bright = items(AoV.views['sd-pages'], markOf('symbol', 'x'))
            .filter(({item}) => (item.opacity === undefined ? 1 : item.opacity) > 0.5);
        check(bright.length === 1 && bright[0].item.datum.x === tx && bright[0].item.datum.y === ty,
            'a page-2 row brightens ' + bright.length + ' points');
        leaveRow(target);
        await settle();

        // --- bars Vega-Lite counts: a bar goes with the rows it counts ---
        body = await open('sd-count', 'raw');
        table = body.querySelector('table');
        same(table.dataset.htmxoLink, 'aov:sd-count', 'the counted table group');
        const gCol = [...table.tHead.rows[0].cells].map(c => c.textContent).indexOf('g');
        const barQ = items(AoV.views['sd-count'], item => markOf('rect', 'g')(item) && item.datum.g === 'q')[0];
        pointerAt('sd-count', barQ.x, barQ.y);
        await settle();
        same(litText(table, gCol), ['q', 'q', 'q'], 'bar q lights the rows it counts');
        leave('sd-count');
        await settle();
        const barsBefore = opacities('sd-count', 'rect', 'g');
        const rowP = bodyRows(table).find(r => cellText(r, gCol) === 'p');
        enterRow(rowP);
        await settle();
        const bars = opacities('sd-count', 'rect', 'g');
        check(bars.p === barsBefore.p && bars.q < barsBefore.q, 'row p: bars ' + JSON.stringify(bars));
        leaveRow(rowP);
        await settle();
        same(opacities('sd-count', 'rect', 'g'), barsBefore, 'leaving row p restores the bars');

        // --- a choropleth: a region and its row ---
        body = await open('sd-map', 'raw');
        table = body.querySelector('table');
        same(table.dataset.htmxoLink, 'aov:sd-map', 'the map table group');
        const agsCol = [...table.tHead.rows[0].cells].map(c => c.textContent).indexOf('AGS');
        check(agsCol >= 0, 'no AGS column in the map table');
        const regionOf = item => item.datum.AGS !== undefined ? item.datum.AGS : (item.datum.properties || {}).AGS;
        const regions = () => {
            const out = {};
            items(AoV.views['sd-map'], it => it.mark.role === 'mark' && it.mark.marktype === 'shape' && it.datum && regionOf(it) !== undefined)
                .forEach(({item}) => { out[regionOf(item)] = Math.round((item.opacity === undefined ? 1 : item.opacity) * 1000) / 1000; });
            return out;
        };
        const regionsBefore = regions();
        same(Object.keys(regionsBefore).sort(), ['01001', '01002', '01003'], 'the map\'s regions');
        const row02 = bodyRows(table).find(r => cellText(r, agsCol) === '01002');
        enterRow(row02);
        await settle();
        const dimmed = regions();
        check(dimmed['01002'] === regionsBefore['01002'] && dimmed['01001'] < regionsBefore['01001'] &&
            dimmed['01003'] < regionsBefore['01003'], 'row 01002: regions ' + JSON.stringify(dimmed));
        leaveRow(row02);
        await settle();
        same(regions(), regionsBefore, 'leaving row 01002 restores the regions');
        const region03 = items(AoV.views['sd-map'], it => it.mark.role === 'mark' && it.mark.marktype === 'shape' &&
            it.datum && regionOf(it) === '01003')[0];
        pointerAt('sd-map', region03.x, region03.y);
        await settle();
        same(litText(table, agsCol), ['01003'], 'region 01003 lights its row');
        leave('sd-map');
        await settle();
        check(lit(table).length === 0, 'a map row is still lit after the pointer left');

        // --- the ⬇ HTML card: the saved file keeps the link on its own ---
        // (the user's acceptance note on the keys protocol: "works reliably,
        // both for interactive apps but also for static snapshots").
        let saved = null;
        const trigger = AoV._triggerDownload;
        AoV._triggerDownload = function (text, filename, mime) { saved = {text, filename, mime}; };
        try { await AoV.downloadPlotHtml('sd-scatter', 'saved-scatter'); } finally { AoV._triggerDownload = trigger; }
        check(saved && saved.text.includes('table[data-htmxo-link]'), 'the saved card has no table link CSS');
        const frame = document.createElement('iframe');
        frame.style.cssText = 'width:800px;height:900px;border:0';
        document.body.append(frame);
        frame.srcdoc = saved ? saved.text : '';
        let win = null;
        for (let i = 0; i < 500; i++) {
            win = frame.contentWindow;
            if (win && win.AoV && win.AoV.views && win.AoV.views['sd-scatter'] && !win.AoV._inFlight['sd-scatter']) break;
            await pause();
        }
        const savedView = win && win.AoV && win.AoV.views && win.AoV.views['sd-scatter'];
        check(!!savedView, 'the saved card did not render');
        if (savedView) {
            const details = win.document.getElementById('sd-scatter').closest('figure').querySelector('details.aov-data-preview');
            details.open = true;
            const button = details.querySelector('button[data-view="raw"]');
            if (button) win.AoV.toggleDataView(button, 'raw');
            const savedBody = details.querySelector('.aov-data-raw-body');
            for (let i = 0; i < 200 && !(savedBody && savedBody.querySelector('table')); i++) await pause();
            const savedTable = savedBody && savedBody.querySelector('table');
            same(savedTable && savedTable.dataset.htmxoLink, 'aov:sd-scatter', 'the saved card\'s table group');
            if (savedTable) {
                const savedBefore = opacities('sd-scatter', 'symbol', 'name', win);
                const savedRowA = bodyRows(savedTable).find(r => cellText(r, nameCol) === 'a');
                savedRowA.cells[0].dispatchEvent(new win.PointerEvent('pointerover',
                    {bubbles: true, pointerType: 'mouse', relatedTarget: null}));
                await settle();
                const savedOp = opacities('sd-scatter', 'symbol', 'name', win);
                check(savedOp.a === savedBefore.a && savedOp.b < savedBefore.b && savedOp.c < savedBefore.c,
                    'saved card, row a: opacities ' + JSON.stringify(savedOp) + ', before ' + JSON.stringify(savedBefore));
                check(lit(savedTable).length === 1 && lit(savedTable)[0] === savedRowA, 'the saved card\'s hovered row is not lit alone');
                // HTMXObjects' CSS, carried in the saved file, outlines the lit row.
                same([win.getComputedStyle(savedRowA).outlineStyle, win.getComputedStyle(bodyRows(savedTable)
                    .find(r => r !== savedRowA)).outlineStyle], ['solid', 'none'], 'the saved card\'s row outlines');
                savedRowA.cells[0].dispatchEvent(new win.PointerEvent('pointerout',
                    {bubbles: true, pointerType: 'mouse', relatedTarget: null}));
                await settle();
                same(opacities('sd-scatter', 'symbol', 'name', win), savedBefore, 'saved card: leaving row a restores the points');
            }
        }
        frame.remove();
    } catch (e) {
        failures.push('driver error: ' + (e && e.stack || e));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-show-data-link-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
