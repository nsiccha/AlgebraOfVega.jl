// The readout in the browser: a rule at the nearest x under the pointer and
// one box listing every series' value there, its link-group behaviour when
// the link key is the x field, and link groups keyed by dates (the key as
// Julia writes it, not Vega's epoch milliseconds). Pointers are sent the way
// a browser does: pointermove and mousemove at view coordinates.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    const settle = async () => { await pause(); await pause(); await pause(); };
    async function ready(id, previous) {
        for (let i = 0; i < 500; i++) {
            const view = AoV.views[id];
            if (view && view !== previous && !AoV._inFlight[id]) return view;
            await pause();
        }
        throw new Error(id + ': embed did not complete');
    }
    const links = [];
    document.addEventListener('htmxo:link', e => links.push(e.detail));

    // Scenegraph items matching `pred`, with their position in view
    // coordinates: a line or area point's own x and y (its bounds span the
    // whole path), the centre of any other item.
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
    const mark = (type, field, value) => it => it.mark.role === 'mark' && it.mark.marktype === type &&
        it.datum && +it.datum[field] === +value;
    // A pointer at view coordinates: through the view origin plus its padding.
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
        document.getElementById(id).dispatchEvent(new PointerEvent('pointerleave', {pointerId: 1, pointerType: 'mouse'}));
    }
    // The box a plot shows: its lines, or null when hidden.
    function box(id) {
        const b = document.querySelector('#' + id + ' .aov-readout');
        return b && b.style.display !== 'none' ? b.innerText.split('\n').map(s => s.trim()).filter(Boolean) : null;
    }
    function ruleLeft(id) {
        const r = document.querySelector('#' + id + ' .aov-readout-rule');
        return r && r.style.display !== 'none' ? r.getBoundingClientRect().left : null;
    }
    const announce = (group, key) => document.dispatchEvent(new CustomEvent('htmxo:link',
        {detail: {group, key, keys: key === null ? [] : [key], source: null}}));
    const opacityOf = (view, type, field, value) => {
        const found = items(view, mark(type, field, value));
        return found.length ? Math.round((found[0].item.opacity === undefined ? 1 : found[0].item.opacity) * 1000) / 1000 : null;
    };
    const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
    const t = h => +new Date(2026, 2, 15, h);   // Vega reads `2026-03-15T0h:00:00` as local time

    try {
        // A real hit selects one observation, even on the side of the
        // symbol closer to the fit's next x. The other runs stay hidden.
        for (const id of ['ro-cloud', 'ro-independent', 'ro-time']) {
            const v = await ready(id);
            const comparison = ['C: 14', 'Fit: 18.0 (16.0–20.0)'];
            links.length = 0;
            for (const [series, value] of [['A', 4], ['A', 7], ['Fit', 10], ['C', 14]]) {
                const dot = items(v, mark('symbol', 'value', value))[0];
                pointerAt(id, dot.x + (value === 7 ? 3 : 0), dot.y);
                await settle();
                const seen = AoV._hovers[id] && AoV._hovers[id].row;
                check(seen && seen.series === series && seen.value === value, id + ' missed point ' + value);
                const first = series + ': ' + value;
                const expected = ['Time: 2', first, ...comparison.filter(row => row !== first)];
                check(same(box(id), expected), id + ' over ' + first + ': ' + JSON.stringify(box(id)));
                const top = document.querySelector('#' + id + ' .aov-readout > :nth-child(2)');
                check(top && top.style.fontWeight === '600', id + ' no emphasis on ' + first);
                if (id === 'ro-cloud') check(links.length && links[links.length - 1].key === series,
                    'linked group disagrees with ' + first);
            }
            if (id === 'ro-time') check(same(links.map(l => l.keys), [['2']]), 'time links ' + JSON.stringify(links));
            if (id === 'ro-independent') check(!links.length, 'unlinked chart sent a key');
            const gap = items(v, mark('symbol', 'hidden', 2))[0];
            pointerAt(id, gap.x, gap.y);
            await settle();
            check(same(box(id), ['Time: 2', ...comparison]), id + ' over passive point: ' + JSON.stringify(box(id)));
            // No other series at this x. Keep the point's own fields.
            const lone = items(v, mark('symbol', 'value', 9))[0];
            pointerAt(id, lone.x, lone.y);
            await settle();
            const own = document.getElementById('vg-tooltip-element');
            check(!box(id) && own && own.style.visibility !== 'hidden' && own.textContent.includes('D'),
                id + ' lost the tooltip where there is no comparison');
            leave(id);
            await settle();
        }

        let view = await ready('ro-series');
        await ready('ro-facet');
        await ready('ro-off');
        await ready('ro-bars');
        await ready('ro-dates');

        // --- plans ---
        check(!!(AoV._readouts['ro-series'] && AoV._readouts['ro-series'].plan), 'ro-series has no readout plan');
        check(!(AoV._readouts['ro-off'] && AoV._readouts['ro-off'].plan), 'readout=false still planned a readout');
        check(!!(AoV._readouts['ro-bars'] && AoV._readouts['ro-bars'].plan), 'readout=true gave bars no readout');
        check(!(AoV._readouts['ro-dates'] && AoV._readouts['ro-dates'].plan), 'a scatter got a readout by default');

        // --- the box and rule at the nearest x ---
        const at1 = items(view, mark('line', 't', t(1)))[0];
        check(!!at1, 'no line item at 01:00');
        links.length = 0;
        pointerAt('ro-series', at1.x + 3, 20);
        await settle();
        const got = box('ro-series');
        check(same(got, ['2026-03-15 01:00', 'A: 11.0 (9.0–13.0)', 'B: 21.0 (19.0–23.0)', 'Level (cm): 16.25']),
            'box at 01:00: ' + JSON.stringify(got));
        const canvas = document.querySelector('#ro-series canvas');
        const vx = canvas.getBoundingClientRect().left + view.origin()[0] + view.padding().left + at1.x;
        check(Math.abs(ruleLeft('ro-series') - vx) < 1.5, 'rule at ' + ruleLeft('ro-series') + ', the 01:00 line point at ' + vx);
        // The x is announced as Julia writes the DateTime, not Vega's epoch ms.
        check(same(links.map(l => l.keys), [['2026-03-15T01:00:00']]),
            'announced ' + JSON.stringify(links.map(l => l.keys)));
        // The mark tooltip stands down while the box shows.
        const tip = document.getElementById('vg-tooltip-element');
        check(!tip || tip.style.visibility === 'hidden', 'tooltip visible beside the readout');
        // Nearest x: a pointer just right of 02:00 reads 02:00.
        const at2 = items(view, mark('line', 't', t(2)))[0];
        pointerAt('ro-series', at2.x + 4, 60);
        await settle();
        check(same(box('ro-series') && box('ro-series')[0], '2026-03-15 02:00'), 'nearest x: ' + JSON.stringify(box('ro-series')));
        links.length = 0;
        leave('ro-series');
        await settle();
        check(box('ro-series') === null && ruleLeft('ro-series') === null, 'box kept after the pointer left');
        check(same(links.map(l => l.keys), [[]]), 'leaving announced ' + JSON.stringify(links.map(l => l.keys)));
        check(!tip || tip.style.visibility === '', 'tooltip still hidden after the readout ended');

        // --- another member announces one x: the readout shows it, nothing dims ---
        const lineBefore = opacityOf(view, 'line', 't', t(3));
        announce('hours', '2026-03-15T03:00:00');
        await settle();
        check(same(box('ro-series') && box('ro-series')[0], '2026-03-15 03:00'),
            'announced 03:00, box ' + JSON.stringify(box('ro-series')));
        check(opacityOf(view, 'line', 't', t(3)) === lineBefore, 'a line dimmed for an announced x');
        check(opacityOf(view, 'symbol', 't', t(0)) === opacityOf(view, 'symbol', 't', t(3)),
            'points dimmed for an announced x');
        announce('hours', null);
        await settle();
        check(box('ro-series') === null, 'box kept after the announcement ended');

        // --- readout=false: no box ---
        const off = AoV.views['ro-off'];
        const offAt = items(off, mark('line', 't', t(1)))[0];
        pointerAt('ro-off', offAt.x, 20);
        await settle();
        check(box('ro-off') === null, 'readout=false showed ' + JSON.stringify(box('ro-off')));
        leave('ro-off');

        // --- readout=true on bars over time ---
        const bars = AoV.views['ro-bars'];
        const bar = items(bars, mark('rect', 't', t(2)))[0];
        pointerAt('ro-bars', bar.x, bar.y);
        await settle();
        check(same(box('ro-bars'), ['2026-03-15 02:00', 'Rain (mm/h): 1.5']), 'bars box: ' + JSON.stringify(box('ro-bars')));
        leave('ro-bars');

        // --- facets: the panel under the pointer ---
        const facet = AoV.views['ro-facet'];
        const q3 = items(facet, it => it.mark.role === 'mark' && it.mark.marktype === 'line' &&
            it.datum && it.datum.g === 'q' && it.datum.x === 3)[0];
        check(!!q3, 'no q-panel line item at x = 3');
        pointerAt('ro-facet', q3.x + 2, q3.y);
        await settle();
        check(same(box('ro-facet'), ['x: 3', 'v: 30']), 'facet box: ' + JSON.stringify(box('ro-facet')));
        leave('ro-facet');

        // --- a link group keyed by a Date ---
        const dates = AoV.views['ro-dates'];
        const before = opacityOf(dates, 'symbol', 'v', 2);
        announce('days', '2026-03-02');
        await settle();
        check(opacityOf(dates, 'symbol', 'v', 2) === before && opacityOf(dates, 'symbol', 'v', 1) < before,
            'Date key: point opacities ' + JSON.stringify([opacityOf(dates, 'symbol', 'v', 1), opacityOf(dates, 'symbol', 'v', 2)]));
        announce('days', null);
        await settle();
        links.length = 0;
        const p3 = items(dates, mark('symbol', 'v', 3))[0];
        pointerAt('ro-dates', p3.x, p3.y);
        await settle();
        check(links.some(l => same(l.keys, ['2026-03-03'])), 'Date key announced ' + JSON.stringify(links.map(l => l.keys)));
        leave('ro-dates');

        // --- a re-embed keeps the readout working ---
        AoV.embed('ro-series', JSON.parse(JSON.stringify(AoV._origSpecs['ro-series'])));
        view = await ready('ro-series', view);
        const again = items(view, mark('line', 't', t(1)))[0];
        pointerAt('ro-series', again.x, 20);
        await settle();
        check(same(box('ro-series') && box('ro-series')[0], '2026-03-15 01:00'),
            'after a re-embed: ' + JSON.stringify(box('ro-series')));
        leave('ro-series');

        // --- a wash: `visual(Band; inspectable=false)` from 0 to the line ---
        // The band is left out of the readout, so the line reads as a line,
        // to four significant digits, not as `0.41 (0.00–0.41)`.
        const readAt = async (id, x) => {
            const v = await ready(id);
            const it = items(v, mark('line', 'hour', x))[0];
            if (!it) return 'no line item at hour ' + x;
            pointerAt(id, it.x + 3, it.y);
            await settle();
            const got = box(id);
            leave(id);
            await settle();
            return got;
        };
        let got2 = await readAt('ro-wash', 11);
        check(same(got2, ['Hour: 11', 'Added dose rate: 0.4096']), 'wash under a line: ' + JSON.stringify(got2));
        got2 = await readAt('ro-wash-label', 11);
        check(same(got2, ['Hour: 11', 'Added dose rate: 0.4096']), 'unlabelled wash, labelled line: ' + JSON.stringify(got2));
        // An inspectable Band under a line of the same name is that line's interval.
        got2 = await readAt('ro-band', 11);
        check(same(got2, ['Hour: 11', 'Added dose rate: 0.41 (0.00–0.41)']), 'inspectable band: ' + JSON.stringify(got2));
        // The wash as a stacked panel under bars: one box, the bars' value and the line's.
        got2 = await readAt('ro-wash-stack', 11);
        check(same(got2, ['Hour: 11', 'Rain (mm/h): 0', 'Added dose rate: 0.4096']), 'stacked wash: ' + JSON.stringify(got2));
        check(document.querySelectorAll('#ro-wash-stack .aov-readout-panel').length === 0,
            'a stack of single uncoloured series got panel headings');

        // --- a stack whose panels share a colour field: each panel's own
        // series, under its y title; the uncoloured panel below unheaded ---
        const scen = await ready('ro-stack-scenarios');
        const expected = ['Day: 2', 'Plasma (ng/mL)', 'S1: 120 (60–240)', 'S2: 1,200 (900–1,500)',
            'PBMC (%)', 'S1: −49.8 (−53.5 – −46.5)', 'S2: −40.0 (−44.0 – −36.0)',
            'CSF (%)', 'S1: −50.2 (−53.3 – −45.1)', 'S2: −30 (−35 – −25)', 'Dose (mg): 100'];
        const lines2 = items(scen, mark('line', 'day', 2));
        check(lines2.length >= 4, 'stack: ' + lines2.length + ' line items at day 2');
        // From the top panel and from the bottom one: the same box.
        for (const it of [lines2[0], lines2[lines2.length - 1]].filter(Boolean)) {
            pointerAt('ro-stack-scenarios', it.x + 3, it.y);
            await settle();
            const got = box('ro-stack-scenarios');
            check(same(got, expected), 'stack at y ' + Math.round(it.y) + ': ' + JSON.stringify(got));
        }
        const heads = [...document.querySelectorAll('#ro-stack-scenarios .aov-readout-panel')].map(h => h.textContent);
        check(same(heads, ['Plasma (ng/mL)', 'PBMC (%)', 'CSF (%)']), 'panel headings ' + JSON.stringify(heads));
        // Headed rows are indented; the uncoloured panel's row, named by its title, is not.
        const rows = [...document.querySelectorAll('#ro-stack-scenarios .aov-readout > div')]
            .filter(r => !r.classList.contains('aov-readout-panel')).slice(1);
        const indents = rows.map(r => [r.textContent.split(':')[0], r.style.paddingLeft]);
        check(same(indents, [['S1', '0.9em'], ['S2', '0.9em'], ['S1', '0.9em'], ['S2', '0.9em'],
            ['S1', '0.9em'], ['S2', '0.9em'], ['Dose (mg)', '']]), 'indents ' + JSON.stringify(indents));
        leave('ro-stack-scenarios');
        await settle();

        // --- each layer's own series (snag `embedded-hand-wr-eae60371`) ---
        // The pointer just beside a line's point at `x` (`dx` px off it).
        const readLine = async (id, field, x, dx) => {
            const v = await ready(id);
            const it = items(v, mark('line', field, x))[0];
            if (!it) return 'no line item at ' + field + ' ' + x;
            pointerAt(id, it.x + dx, it.y);
            await settle();
            const got = box(id);
            leave(id);
            await settle();
            return got;
        };
        // Layers coloured by a constant (`color.datum`) are named by their
        // legend entry: the rule's interval goes with the binned mean's point
        // of the same entry, never with the fitted line under the same y title.
        let got3 = await readLine('ro-datum', 'x', 1, 3);
        check(same(got3, ['Start: 1', 'Binned mean (± 2 SE): 20.4 (17.3–23.4)', 'Fit: 19.85']),
            'datum-named layers: ' + JSON.stringify(got3));
        // Unnamed layers of one y title that draw different columns are two
        // rows, here named by their tooltip titles; the interval goes with
        // the value layer drawn next after it.
        got3 = await readLine('ro-nodatum', 'x', 1, 3);
        check(same(got3, ['Start: 1', 'Mean change (nats): 20.4 (17.3–23.4)', 'Fitted change (nats): 19.85']),
            'one y title, two columns: ' + JSON.stringify(got3));
        // A line with a point overlay is read, and an area titled only by
        // `axis.title` is that line's interval: 241.1 (−1,208.7 – 698.3), a
        // width of 1,907, at its hundreds (before snag `interval-tooltip-12d2eef3`,
        // every digit of a width from 100 up: `241 (−1,209 – 698)`).
        got3 = await readLine('ro-overlay', 'x', 3, -3);
        check(same(got3, ['Iteration: 3', 'Log density (nats): 200 (−1,200 – 700)']),
            'line with points over an area: ' + JSON.stringify(got3));
        got3 = await readLine('ro-scatterlines', 'hour', 11, 3);
        check(same(got3, ['Hour: 11', 'Added dose rate: 0.4096']), 'ScatterLines: ' + JSON.stringify(got3));
        // The same shapes from the algebra: a Band, the points and a step
        // line under one label; the auto tooltips share it, so both rows
        // keep it.
        got3 = await readLine('ro-shared', 'x', 1, 3);
        check(same(got3, ['Start: 1', 'Change: 20.4 (17.3–23.4)', 'Change: 19.85']),
            'algebra layers of one label: ' + JSON.stringify(got3));
        // `color=direct("Model")` is a constant colour too: its legend entry names it.
        got3 = await readLine('ro-direct', 'hour', 11, 3);
        check(same(got3, ['Hour: 11', 'Model: 0.4096']), 'direct colour: ' + JSON.stringify(got3));
        // Counts in German: the interval at the ten thousands its width sets,
        // in millions (todo `0qd62tu`; before, `2.240.000 (1.960.000–2.550.000)`),
        // the observed value grouped and in full (snag `interval-tooltip-12d2eef3`).
        got3 = await readLine('ro-counts', 'datum', Date.UTC(2027, 7, 1), 3);
        check(same(got3, ['2027-08-01', 'Prognose: 2,24\u00a0Mio. (1,96–2,55\u00a0Mio.)', 'amtliche Statistik: 1.437.000']),
            'counts in German: ' + JSON.stringify(got3));
        // The same text the tooltip row of that month writes.
        const rowAug = items(AoV.views['ro-counts'], it => it.datum && it.datum.__aov_estimate !== undefined &&
            +it.datum.datum === Date.UTC(2027, 7, 1)).map(o => o.item.datum.__aov_estimate);
        check(rowAug.length > 0 && rowAug.every(t => 'Prognose: ' + t === got3[1]),
            'readout and tooltip row: ' + JSON.stringify(rowAug));
        // Every magnitude, in the words of the plot's locale; a range alone
        // takes the unit of its upper bound; below 10,000 and a lone value in full.
        const deWords = AoV._compactWords(AoV._cur['ro-counts'].spec), deView = AoV.views['ro-counts'];
        const enView = AoV.views['ro-series'], enWords = AoV._compactWords(AoV._cur['ro-series'].spec);
        for (const [view, words, s, want] of [
            [deView, deWords, {median: 22430, lo: 21510, hi: 23320}, '22,4\u00a0Tsd. (21,5–23,3\u00a0Tsd.)'],
            [deView, deWords, {median: 22300, lo: 13100, hi: 34200}, '22\u00a0Tsd. (13–34\u00a0Tsd.)'],
            [deView, deWords, {median: 2.3e9, lo: 2.1e9, hi: 2.5e9}, '2,30\u00a0Mrd. (2,10–2,50\u00a0Mrd.)'],
            [deView, deWords, {median: 1.2e13, lo: 1.1e13, hi: 1.3e13}, '12,0\u00a0Bio. (11,0–13,0\u00a0Bio.)'],
            [deView, deWords, {median: null, lo: 1961148, hi: 2547167}, '1,96–2,55\u00a0Mio.'],
            [deView, deWords, {median: 9870, lo: 9800, hi: 9940}, '9.870 (9.800–9.940)'],
            // Without an interval (decision `0n8bisj`): a plain line's
            // whole number exactly, another value at four significant digits,
            // from 10,000 on in its unit; an estimate whose band has no bounds
            // here at two, and at three below, as `format_interval` writes it.
            [deView, deWords, {median: 1437000, lo: null, hi: null}, '1.437.000'],
            [deView, deWords, {median: 2243517, lo: null, hi: null}, '2.243.517'],
            [deView, deWords, {median: 2237982.4, lo: null, hi: null}, '2,238\u00a0Mio.'],
            [deView, deWords, {median: 2240000.3, lo: null, hi: null}, '2,24\u00a0Mio.'],
            [deView, deWords, {median: 22430.6, lo: null, hi: null}, '22,43\u00a0Tsd.'],
            [deView, deWords, {median: 9999.7, lo: null, hi: null}, '10\u00a0Tsd.'],
            [deView, deWords, {median: 1234.5678, lo: null, hi: null}, '1.235'],
            [deView, deWords, {median: 0.4096, lo: null, hi: null}, '0,4096'],
            [deView, null, {median: 2237982.4, lo: null, hi: null}, '2.238.000'],
            [deView, deWords, {median: 1437000, lo: null, hi: null, banded: true}, '1,4\u00a0Mio.'],
            [deView, deWords, {median: 263456, lo: null, hi: null, banded: true}, '263\u00a0Tsd.'],
            [deView, deWords, {median: 999700, lo: null, hi: null, banded: true}, '1,0\u00a0Mio.'],
            [deView, deWords, {median: 9870, lo: null, hi: null, banded: true}, '9.870'],
            [deView, deWords, {median: 1234.5678, lo: null, hi: null, banded: true}, '1.235'],
            [deView, deWords, {median: 0.4096, lo: null, hi: null, banded: true}, '0,410'],
            // A rounded number keeps its zeros; an exact one has none.
            [enView, enWords, {median: 1.0004, lo: null, hi: null, banded: true}, '1.00'],
            [deView, deWords, {median: 12.04, lo: null, hi: null, banded: true}, '12,0'],
            [enView, enWords, {median: 7, lo: null, hi: null, banded: true}, '7'],
            [enView, enWords, {median: 0.1 + 0.2, lo: null, hi: null, banded: true}, '0.3'],
            [enView, enWords, {median: 9996, lo: 9996, hi: 9996}, '10.0k (10.0–10.0k)'],
            [enView, enWords, {median: -12.35, lo: null, hi: null, banded: true}, '−12.4'],
            [enView, enWords, {median: 12.3456, lo: null, hi: null}, '12.35'],
            // Without compact words every whole unit stays.
            [deView, null, {median: 2237982.4, lo: null, hi: null, banded: true}, '2.237.982'],
            // A width of zero, alone and with an estimate.
            [enView, enWords, {median: 65.89553, lo: 65.89553, hi: 65.89553}, '65.9 (65.9–65.9)'],
            [enView, enWords, {median: null, lo: 4490.304, hi: 4490.304}, '4,490–4,490'],
            [deView, deWords, {median: null, lo: 22430.123, hi: 22430.123}, '22,4–22,4\u00a0Tsd.'],
            [enView, enWords, {median: -0.42, lo: -0.42, hi: -0.42}, '−0.42 (−0.42 – −0.42)'],
            [enView, enWords, {median: 2243517, lo: null, hi: null, banded: true}, '2.2M'],
            [deView, null, {median: 2237982, lo: 1961148, hi: 2547167}, '2.240.000 (1.960.000–2.550.000)'],
            [enView, enWords, {median: 2237982, lo: 1961148, hi: 2547167}, '2.24M (1.96–2.55M)'],
            [enView, enWords, {median: 999800, lo: 990000, hi: 999960}, '0.9998M (0.9900–1.0000M)'],
            [enView, enWords, {median: -2250, lo: -2500, hi: -1500}, '−2,300 (−2,500 – −1,500)']]) {
            const text = AoV._readoutText(view, s, words);
            check(text === want, 'readout text ' + JSON.stringify(s) + ': ' + JSON.stringify(text));
        }

        // The numeric x heading and plain values share the four-digit rule.
        for (const [view, words, value, want] of [
            [enView, enWords, 0, '0'],
            [enView, enWords, 0.0001, '0.0001'],
            [deView, deWords, -0.0001, '−0,0001'],
            [enView, enWords, 9.9999e-5, '0.0001'],
            [enView, enWords, 9.9999e-6, '1·10⁻⁵'],
            [enView, enWords, 5.52187e-161, '5.522·10⁻¹⁶¹'],
            [deView, deWords, -5.177e-230, '−5,177·10⁻²³⁰'],
            [enView, null, Number.MIN_VALUE, '4.941·10⁻³²⁴']]) {
            const text = AoV._readoutText(view, {median: value, lo: null, hi: null}, words);
            const heading = AoV._readoutHeading(view, {xTitle: 'Dose'}, value);
            check(text === want && heading === 'Dose: ' + want, value + ' gave ' + text + ' and ' + heading);
        }

        // Hover alone must not extend a fitted or scrolling figure, even
        // when neither side of the rule has room for a long series name.
        const densityId = 'ro-density', density = await ready(densityId);
        const plot = document.getElementById(densityId), frame = plot.closest('.aov-plot-area');
        frame.style.overflowX = 'auto';
        for (const [width, x, want] of [[800, 1, '5.522·10⁻¹⁶¹'], [260, 1, '5.522·10⁻¹⁶¹'], [260, 3, '5.177·10⁻²³⁰']]) {
            frame.style.width = width + 'px';
            frame.scrollLeft = x === 3 ? frame.scrollWidth : 0;
            await settle();
            const before = frame.scrollWidth, scroll = frame.scrollLeft;
            check((before > width) === (width === 260) && (scroll > 0) === (x === 3), 'density frame at ' + x + ': ' + before);
            const point = items(density, mark('area', 'x', x))[0];
            pointerAt(densityId, point.x, density.height() / 2);
            await settle();
            const rows = box(densityId), b = plot.querySelector('.aov-readout');
            check(rows && rows.includes('Joint: ' + want) && rows.includes('Reference'.repeat(7) + ': 0.8954'),
                'density rows: ' + JSON.stringify(rows));
            const rect = b.getBoundingClientRect(), bounds = frame.getBoundingClientRect();
            check(rect.left >= bounds.left - 0.5 && rect.right <= bounds.right + 0.5 && b.scrollWidth <= b.clientWidth &&
                frame.scrollWidth === before && frame.scrollLeft === scroll, 'density readout overflow at ' + x + ' in ' + width);
            const longRow = Array.from(b.children).find(row => row.textContent.startsWith('Reference'));
            const dot = longRow.querySelector('span').getBoundingClientRect(), label = document.createRange();
            label.selectNodeContents(longRow.lastChild);
            const firstLine = label.getClientRects()[0];
            check(dot.top >= firstLine.top && dot.bottom <= firstLine.bottom, 'series colour separated from its label');
            leave(densityId);
            await settle();
            check(frame.scrollWidth === before && frame.scrollLeft === scroll, 'density frame changed on leave');
        }

        // A figure whose only line is passive gets no readout.
        await ready('ro-passive');
        check(!(AoV._readouts['ro-passive'] && AoV._readouts['ro-passive'].plan), 'a passive line got a readout');
        const pl = items(AoV.views['ro-passive'], mark('line', 'hour', 11))[0];
        if (pl) { pointerAt('ro-passive', pl.x, pl.y); await settle(); }
        check(!!pl && box('ro-passive') === null, 'passive line: ' + JSON.stringify(pl ? box('ro-passive') : 'no item'));
        if (pl) leave('ro-passive');

        // --- layered histogram + curve (snag `layer-an-ordinar-385449e0`) ---
        const binLo = d => {
            if (!d) return null;
            if ('__bin_lo__' in d) return d.__bin_lo__;
            const k = Object.keys(d).find(k => k.startsWith('bin_') && (k + '_end') in d);
            return k ? d[k] : null;
        };
        const hl = await ready('ro-hist-line');
        check(AoV._readouts['ro-hist-line'].plan.xTitle === 'Value (min)',
            'hist-line xTitle: ' + AoV._readouts['ro-hist-line'].plan.xTitle);
        const hbar1 = items(hl, it => it.mark.role === 'mark' && it.mark.marktype === 'rect' && binLo(it.datum) === 1)[0];
        check(!!hbar1, 'no hist-line bar [1,2)');
        if (hbar1) {
            // Directly on bar [1, 2) below the line stroke: bin range + count bold first alongside curve.
            pointerAt('ro-hist-line', hbar1.x, hbar1.item.y2 - 10);
            await settle();
            check(same(box('ro-hist-line'), ['Value (min): 1.5', 'Draws per bin (1–2): 4', 'Reference: 1.75']),
                'hist-line bar center: ' + JSON.stringify(box('ro-hist-line')));
            const firstRow = document.querySelector('#ro-hist-line .aov-readout > :nth-child(2)');
            check(firstRow && firstRow.style.fontWeight === '600', 'hist-line hovered bar not bold');
            // Near the right edge of bar [1, 2) (below the line stroke): still pinned to [1, 2), never jumping to empty [2, 3).
            pointerAt('ro-hist-line', hbar1.item.x2 - 2, hbar1.item.y2 - 10);
            await settle();
            check(same(box('ro-hist-line'), ['Value (min): 1.75', 'Draws per bin (1–2): 4', 'Reference: 1.875']),
                'hist-line bar right edge: ' + JSON.stringify(box('ro-hist-line')));
            // Directly on the line stroke over bar [1, 2) at x = 1.5: both shown, neither bold.
            const l15 = items(hl, mark('line', 'd', 1.5))[0];
            pointerAt('ro-hist-line', l15.x, l15.y);
            await settle();
            check(same(box('ro-hist-line'), ['Value (min): 1.5', 'Draws per bin (1–2): 4', 'Reference: 1.75']),
                'hist-line on line stroke: ' + JSON.stringify(box('ro-hist-line')));
            const onLineRow = document.querySelector('#ro-hist-line .aov-readout > :nth-child(2)');
            check(onLineRow && onLineRow.style.fontWeight !== '600', 'hist-line on line stroke unexpectedly bold');
            // Empty space above short bar [0, 1) (top y=65) at x = 0.25: both shown, rule at curve x = 0.25, neither bold.
            const l025 = items(hl, mark('line', 'd', 0.25))[0];
            pointerAt('ro-hist-line', l025.x, 8);
            await settle();
            check(same(box('ro-hist-line'), ['Value (min): 0.25', 'Draws per bin (0–1): 2', 'Reference: 1.125']),
                'hist-line above bar: ' + JSON.stringify(box('ro-hist-line')));
            const aboveRow = document.querySelector('#ro-hist-line .aov-readout > :nth-child(2)');
            check(aboveRow && aboveRow.style.fontWeight !== '600', 'hist-line above bar unexpectedly bold');
            const hlCanvas = document.querySelector('#ro-hist-line canvas');
            const wantRule = hlCanvas.getBoundingClientRect().left + hl.origin()[0] + hl.padding().left + l025.x;
            check(Math.abs(ruleLeft('ro-hist-line') - wantRule) < 1.5,
                'hist-line rule at ' + ruleLeft('ro-hist-line') + ', expected ' + wantRule);
            // Empty bin [2, 3) at x = 2.5: only the curve row shows.
            const l25 = items(hl, mark('line', 'd', 2.5))[0];
            pointerAt('ro-hist-line', l25.x, 8);
            await settle();
            check(same(box('ro-hist-line'), ['Value (min): 2.5', 'Reference: 2.25']),
                'hist-line empty bin: ' + JSON.stringify(box('ro-hist-line')));
            // Closed right endpoint of top bin [3, 4]: matches bar [3, 4] (count 1).
            const l40 = items(hl, mark('line', 'd', 4))[0];
            pointerAt('ro-hist-line', l40.x, 8);
            await settle();
            check(same(box('ro-hist-line'), ['Value (min): 4', 'Draws per bin (3–4): 1', 'Reference: 3']),
                'hist-line top edge: ' + JSON.stringify(box('ro-hist-line')));
            leave('ro-hist-line');
            await settle();
        }

        // Stacked coloured histogram after an unlabelled line: inherits xTitle,
        // lists every category in the bin, and bolds the hovered segment first.
        const hs = await ready('ro-hist-stack');
        check(AoV._readouts['ro-hist-stack'].plan.xTitle === 'Score',
            'hist-stack xTitle: ' + AoV._readouts['ro-hist-stack'].plan.xTitle);
        const segB = items(hs, it => it.mark.role === 'mark' && it.mark.marktype === 'rect' &&
            binLo(it.datum) === 0 && it.datum.g === 'B')[0];
        const segA = items(hs, it => it.mark.role === 'mark' && it.mark.marktype === 'rect' &&
            binLo(it.datum) === 0 && it.datum.g === 'A')[0];
        check(!!segB && !!segA, 'missing stacked histogram segments');
        if (segB && segA) {
            pointerAt('ro-hist-stack', segB.x, segB.y);
            await settle();
            check(same(box('ro-hist-stack'), ['Score: 0.5', 'B (0–1): 1', 'A (0–1): 2', 'Expected: 3.5']),
                'hist-stack over B: ' + JSON.stringify(box('ro-hist-stack')));
            check(document.querySelector('#ro-hist-stack .aov-readout > :nth-child(2)').style.fontWeight === '600',
                'hist-stack B not bold');
            pointerAt('ro-hist-stack', segA.x, segA.y);
            await settle();
            check(same(box('ro-hist-stack'), ['Score: 0.5', 'A (0–1): 2', 'B (0–1): 1', 'Expected: 3.5']),
                'hist-stack over A: ' + JSON.stringify(box('ro-hist-stack')));
            const sl15 = items(hs, mark('line', 'd', 1.5))[0];
            pointerAt('ro-hist-stack', sl15.x, 4);
            await settle();
            check(same(box('ro-hist-stack'), ['Score: 1.5', 'A (1–2): 1', 'B (1–2): 3', 'Expected: 4.5']),
                'hist-stack above [1,2): ' + JSON.stringify(box('ro-hist-stack')));
            leave('ro-hist-stack');
            await settle();
        }

        // Faceted (col=) pre-binned histogram + curve: maps `__bin_lo__` back to `d`.
        const hf = await ready('ro-hist-facet');
        check(AoV._readouts['ro-hist-facet'].plan.x === 'd',
            'hist-facet plan.x: ' + AoV._readouts['ro-hist-facet'].plan.x);
        const qBars = items(hf, it => it.mark.role === 'mark' && it.mark.marktype === 'rect' &&
            binLo(it.datum) === 1 && it.datum.__count__ === 3);
        check(qBars.length === 1, 'hist-facet Q bar [1,2) count: ' + qBars.length);
        if (qBars.length) {
            pointerAt('ro-hist-facet', qBars[0].x, qBars[0].y);
            await settle();
            check(same(box('ro-hist-facet'), ['Delay: 1.5', 'Count of Records (1–2): 3', 'Model: 4.25']),
                'hist-facet Q bar: ' + JSON.stringify(box('ro-hist-facet')));
            leave('ro-hist-facet');
            await settle();
        }

        // Passive histogram (`inspectable=false`): left out of the readout, xTitle still inherited.
        const hp = await ready('ro-hist-passive');
        const hp15 = items(hp, mark('line', 'd', 1.5))[0];
        if (hp15) {
            pointerAt('ro-hist-passive', hp15.x, hp15.y);
            await settle();
            check(same(box('ro-hist-passive'), ['Passive X: 1.5', 'Reference: 1.75']),
                'hist-passive: ' + JSON.stringify(box('ro-hist-passive')));
            leave('ro-hist-passive');
            await settle();
        }

        // Standalone histogram: opt-in readout=true heads with bin range; default has no readout.
        const ho = await ready('ro-hist-only');
        await ready('ro-hist-default');
        check(!(AoV._readouts['ro-hist-default'] && AoV._readouts['ro-hist-default'].plan),
            'standalone histogram got a readout by default');
        const hoBar = items(ho, it => it.mark.role === 'mark' && it.mark.marktype === 'rect' && binLo(it.datum) === 1)[0];
        if (hoBar) {
            pointerAt('ro-hist-only', hoBar.x, hoBar.y);
            await settle();
            check(same(box('ro-hist-only'), ['Value (min): 1–2', 'Draws per bin: 4']),
                'hist-only readout=true: ' + JSON.stringify(box('ro-hist-only')));
            leave('ro-hist-only');
            await settle();
        }

        // Sparse line (endpoints 0 and 4 only) + histogram: bin [1, 2) (count 2, top well below
        // y=0) shows its own bin range + count both on the bar and in empty space above it.
        const hsp = await ready('ro-hist-sparse');
        const hspBar = items(hsp, it => it.mark.role === 'mark' && it.mark.marktype === 'rect' && binLo(it.datum) === 1)[0];
        if (hspBar) {
            pointerAt('ro-hist-sparse', hspBar.x, hspBar.y);
            await settle();
            check(same(box('ro-hist-sparse'), ['Value (min): 1–2', 'Draws per bin: 2']),
                'hist-sparse bar [1,2): ' + JSON.stringify(box('ro-hist-sparse')));
            pointerAt('ro-hist-sparse', hspBar.x, 8);
            await settle();
            check(same(box('ro-hist-sparse'), ['Value (min): 1–2', 'Draws per bin: 2']),
                'hist-sparse above [1,2): ' + JSON.stringify(box('ro-hist-sparse')));
            leave('ro-hist-sparse');
            await settle();
        }

        // Histogram and curve sharing one `color=:g` field keep both rows under each category name.
        const hsc = await ready('ro-hist-same-color');
        const hsc15 = items(hsc, mark('line', 'd', 1.5))[0];
        if (hsc15) {
            pointerAt('ro-hist-same-color', hsc15.x, 4);
            await settle();
            check(same(box('ro-hist-same-color'), ['Score: 1.5', 'A (1–2): 1', 'A: 1.5', 'B (1–2): 3', 'B: 3.25']),
                'hist-same-color: ' + JSON.stringify(box('ro-hist-same-color')));
            leave('ro-hist-same-color');
            await settle();
        }
    } catch (e) {
        failures.push(String(e && e.stack || e));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-readout-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
