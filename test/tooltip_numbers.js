// The numbers of plain marks' tooltips (see tooltip_numbers.jl), read off the
// drawn items and, for one point, off the page as a reader sees it.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
    const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
    async function until(get, what) {
        for (let i = 0; i < 500; i++) {
            const got = get();
            if (got) return got;
            await sleep(10);
        }
        throw new Error(what + ' was not drawn');
    }
    const ready = id => until(() => AoV.views[id] && !AoV._inFlight[id] && AoV.views[id], id);
    // The drawn data marks with a tooltip, with their centre in view coordinates.
    function items(view) {
        const out = [];
        (function walk(item, dx, dy) {
            if (item.mark && item.mark.role === 'mark' && item.tooltip) {
                const b = item.bounds;
                out.push({item, x: dx + (b.x1 + b.x2) / 2, y: dy + (b.y1 + b.y2) / 2});
            }
            const group = item.mark && item.mark.marktype === 'group';
            (item.items || []).forEach(child => walk(child, group ? dx + (item.x || 0) : dx, group ? dy + (item.y || 0) : dy));
        })(view.scenegraph().root, 0, 0);
        return out;
    }
    // Row `title` of the tooltips of each reading, in order. A scatter draws a
    // point and the area around it that takes the pointer: both must agree.
    const reading = p => (p.item.datum.datum || p.item.datum).i;
    const texts = (view, title) => {
        const byReading = new Map();
        items(view).sort((a, b) => reading(a) - reading(b)).forEach(p => {
            byReading.set(reading(p), (byReading.get(reading(p)) || new Set()).add(p.item.tooltip[title]));
        });
        return [...byReading.values()].map(seen => [...seen].join(' | '));
    };
    const expect = (id, got, want) => check(same(got, want), id + ' reads ' + JSON.stringify(got) + ', not ' + JSON.stringify(want));

    const EN = ['68.89', '−0.9066', '34.84', '−59.61', '2,243,517', '22.43k', '2015', '3.812·10⁻⁵', '0.3', '0'];
    const DE = ['68,89', '−0,9066', '34,84', '−59,61', '2.243.517', '22,43\u00a0Tsd.', '2015', '3,812·10⁻⁵', '0,3', '0'];
    try {
        const points = await ready('tn-points');
        expect('tn-points', texts(points, 'Conc. (ng/mL)'), EN);
        expect('tn-points x', texts(points, 'Reading'), ['1', '2', '3', '4', '5', '6', '7', '8', '9', '10']);
        expect('tn-points colour', texts(points, 'Arm').slice(0, 2), ['a', 'b']);
        // Screen readers hear the same numbers, and a pulse that only changes
        // the width still keeps the texts as they are (_keepTextsPatch).
        const first = items(points).find(p => reading(p) === 1 && p.item.description);
        check(/68\.89(?!\d)/.test(first.item.description), 'description: ' + first.item.description);
        check(AoV._readsRowOnly('{"a": aovNumber(datum["v"], {"from":10000})}'), 'aovNumber counts as reading more than its row');
        // The reporter's reading: the tooltip on the page.
        const canvas = document.querySelector('#tn-points canvas, #tn-points svg'), rect = canvas.getBoundingClientRect();
        const at = {bubbles: true, cancelable: true, pointerId: 1, isPrimary: true, pointerType: 'mouse',
            clientX: rect.left + points.origin()[0] + points.padding().left + first.x,
            clientY: rect.top + points.origin()[1] + points.padding().top + first.y};
        canvas.dispatchEvent(new PointerEvent('pointermove', at));
        canvas.dispatchEvent(new MouseEvent('mousemove', at));
        const tip = await until(() => document.querySelector('#vg-tooltip-element.visible'), 'the tooltip');
        const shown = [...tip.querySelectorAll('td')].map(e => e.textContent);
        check(shown.includes('68.89') && !tip.textContent.includes('68.892'), 'the page shows ' + JSON.stringify(shown));

        expect('tn-de', texts(await ready('tn-de'), 'Conc. (ng/mL)'), DE);
        const bars = await ready('tn-bars');
        expect('tn-bars low', texts(bars, 'Low').slice(0, 4), ['67.66', '−2.141', '33.6', '−60.84']);
        expect('tn-bars high', texts(bars, 'High').slice(0, 4), ['70.13', '0.328', '36.07', '−58.37']);

        // A format the author wrote stays, on a row and for the whole figure;
        // a title that spells the pattern is a title.
        const authored = await ready('tn-authored');
        expect('tn-authored', texts(authored, 'one place').slice(0, 2), ['68.9', '−0.9']);
        expect('tn-authored title', texts(authored, 'format(1, "") left'), EN);
        expect('tn-figure', texts(await ready('tn-figure'), 'Conc. (ng/mL)').slice(0, 2), ['68.8925', '−0.906556']);

        // The edges of a bin are exact.
        const bins = items(await ready('tn-hist')).map(p => p.item.tooltip.Size).sort();
        expect('tn-hist', bins, ['1000 – 1000.25', '1000.25 – 1000.5', '1000.5 – 1000.75']);

        // A cell chart compiles its own view.
        const cell = await until(() => {
            const got = [...document.querySelectorAll('.aov-cell')].map(el => AoV._cellViews.get(el)).filter(Boolean);
            return got.length === 2 && got.every(c => items(c.view).length) && got;
        }, 'the cell charts');
        const areas = cell.flatMap(c => items(c.view).map(p => p.item.tooltip.Area)).sort();
        expect('cells', areas, ['0.5', '1.235', '3', '68.89']);

        // A page without the runtime embeds the same functions.
        const bare = await until(() => window.aovBareViews['tn-bare'], 'tn-bare');
        expect('tn-bare', texts(bare, 'Conc. (ng/mL)'), DE);
    } catch (e) {
        failures.push(String(e && e.stack || e));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-tooltip-numbers-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
