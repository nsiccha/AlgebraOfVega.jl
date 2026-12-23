// Check the final paths, not just the input coordinates. A line through
// centres or a misplaced step can have exactly the right counts.
(async () => {
    const failures = [];
    let checks = 0;
    const check = (ok, msg) => { checks++; if (!ok) failures.push(msg); };
    const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
    async function ready(id) {
        for (let i = 0; i < 500; ++i) {
            const view = id === 'bare' ? window.bareView : AoV.views[id];
            if (view && (id === 'bare' || !AoV._inFlight[id])) return view;
            await sleep(10);
        }
        throw Error(id + ' did not render');
    }

    async function paths(id, view, edges, series) {
        const svg = new DOMParser().parseFromString(await view.toSVG(), 'image/svg+xml');
        const marks = [...svg.querySelectorAll('.mark-area.role-mark path, .mark-line.role-mark path')];
        check(marks.length === 4, id + ' path count ' + marks.length);
        const x = view.scale('x'), y = view.scale('y');
        marks.forEach((mark, i) => {
            const d = mark.getAttribute('d');
            const pts = [...d.matchAll(/[ML]([-\d.]+),([-\d.]+)/g)].map(m => [+m[1], +m[2]]);
            const near = (a, b) => Math.abs(a - b) < 0.01;
            const present = (a, b) => pts.some(([u, v]) => near(u, x(a)) && near(v, y(b)));
            check(pts.every(([u, v], j) => !j || near(u, pts[j-1][0]) || near(v, pts[j-1][1])),
                id + ' diagonal in ' + d);
            for (const heights of series[i]) {
                check(heights.every((h, j) => present(edges[j], h) && present(edges[j+1], h)),
                    id + ' wrong steps for ' + heights + ' in ' + d);
            }
        });
        check(marks[2].getAttribute('stroke-dasharray') !== marks[3].getAttribute('stroke-dasharray'),
            id + ' indistinguishable lines');
    }

    // The drawn legend's entries, or the axes' titles.
    function entries(view, role = 'legend-label') {
        const out = [];
        (function walk(it) {
            if (it.role === role) (it.items || []).forEach(l => out.push(l.text));
            else (it.items || []).forEach(walk);
        })(view.scenegraph().root);
        return out.sort().join('|');
    }

    async function hover(id, view, value, expected) {
        const canvas = document.querySelector('#' + id + ' canvas'), r = canvas.getBoundingClientRect();
        const [u, v] = view.origin(), pad = view.padding();
        const opts = {bubbles:true, pointerType:'mouse', isPrimary:true, pointerId:1,
            clientX:r.left + u + pad.left + view.scale('x')(value),
            clientY:r.top + v + pad.top + view.height()/2};
        canvas.dispatchEvent(new PointerEvent('pointermove', opts));
        canvas.dispatchEvent(new MouseEvent('mousemove', opts));
        await sleep(30);
        const el = document.querySelector('#vg-tooltip-element.visible');
        check(el && getComputedStyle(el).visibility === 'visible', id + ' tooltip hidden at ' + value);
        const cells = [...document.querySelectorAll('#vg-tooltip-element.visible tr')].map(tr =>
            [...tr.cells].map(td => td.textContent));
        const tip = Object.fromEntries(cells);
        check(Object.entries(expected).every(([k, v]) => tip[k] === v),
            id + ' at ' + value + ' got ' + JSON.stringify(tip));
        canvas.dispatchEvent(new PointerEvent('pointerout', opts));
        canvas.dispatchEvent(new MouseEvent('mouseout', opts));
    }
    try {
        const id = document.getElementById('bare') ? 'bare' : 'displayed';
        const view = await ready(id);
        await paths(id, view, [0, 1, 3, 6], [
            [[0.1, 1.1, 0], [3.9, 4.9, 0]], [[1, 2, 0], [3, 4, 0]],
            [[1, 2, 0]], [[2, 3, 0]]
        ]);
        await hover(id, view, 0.95, {Bin:'[0, 1)', Observed:'1', 'Predictive median':'2',
            '95% interval':'0.1–3.9', '50% interval':'1–3'});
        await hover(id, view, 1.05, {Bin:'[1, 3)', Observed:'2', 'Predictive median':'3',
            '95% interval':'1.1–4.9', '50% interval':'2–4'});
        await hover(id, view, 5.95, {Bin:'[3, 6]', Observed:'0', 'Predictive median':'0',
            '95% interval':'0–0', '50% interval':'0–0'});
        if (id === 'displayed') {
            const single = await ready('single');
            await paths('single', single, [2, 5],
                [[[1.025], [1.975]], [[1.25], [1.75]], [[2]], [[1.5]]]);
            await hover('single', single, 3, {'Predictive median':'1.5', '50% interval':'1.25–1.75'});
            const sparse = await ready('sparse');
            await hover('sparse', sparse, 0, {'95% interval':'0–1', '50% interval':'0–1'});
            await hover('sparse', sparse, 2, {'95% interval':'0–0.9', '50% interval':'0–0'});
            // The words follow the locale as the numbers do, in the legend too.
            const german = await ready('german');
            await hover('german', german, 1.05, {Klasse:'[1; 3)', Beobachtet:'2', 'Prädiktiver Median':'3',
                '95%-Intervall':'1,1–4,9', '50%-Intervall':'2–4'});
            // Fractional edges in the locale's decimal mark, and the axes' titles.
            const edges = await ready('edges'), edgesDe = await ready('edges-de');
            await hover('edges', edges, 0, {Bin:'[-0.5, 0.5)'});
            await hover('edges', edges, 1, {Bin:'[0.5, 1.25]'});
            await hover('edges-de', edgesDe, 0, {Klasse:'[-0,5; 0,5)'});
            await hover('edges-de', edgesDe, 1, {Klasse:'[0,5; 1,25]'});
            check(entries(edges, 'axis-title') === 'Count|Value', 'axes ' + entries(edges, 'axis-title'));
            check(entries(edgesDe, 'axis-title') === 'Anzahl|Wert', 'German axes ' + entries(edgesDe, 'axis-title'));
            check(entries(view) === '50% interval|95% interval|Observed|Predictive median', 'legend ' + entries(view));
            check(entries(german) === '50%-Intervall|95%-Intervall|Beobachtet|Prädiktiver Median', 'German legend ' + entries(german));
        }
    } catch (e) {
        failures.push(e.stack || String(e));
    }
    const result = document.createElement('pre');
    result.id = 'ppc-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(result);
})();
