import assert from 'node:assert/strict';
import {withPage} from './chrome.mjs';

// Run inside the page to inspect both the current drawing and the SVG a
// download would contain. A cleared brush can retain a single moveto.
async function snapshot() {
    const view = AoV.views.plot;
    await view.runAsync();
    function inspect(root) {
        const d = root.querySelector('.brush_brush path').getAttribute('d');
        if (d !== '' && !CSS.supports('d', 'path("' + d + '")'))
            throw Error('Invalid SVG brush path: ' + d);
        const points = [...root.querySelectorAll('[aria-roledescription="point"]')];
        return {d, opacity: points.map(p => +p.getAttribute('opacity'))};
    }
    const svg = document.querySelector('#plot svg');
    const saved = new DOMParser().parseFromString(await view.toSVG(), 'image/svg+xml');
    const brush = svg.querySelector('.brush_brush path');
    const {x, y} = new DOMPoint(0, 0).matrixTransform(brush.getScreenCTM());
    const highlighted = [...svg.querySelectorAll('[aria-roledescription="point"]')]
        .filter(p => +p.getAttribute('opacity') === 1)
        .map(p => [p.__data__.datum.x, p.__data__.datum.y]);
    return {x, y, selected: view.data('brush_store').length, length: brush.getTotalLength(),
        highlighted, live: inspect(svg), saved: inspect(saved)};
}

await withPage(async ({command, evaluate, waitFor, errors}) => {
    await command('Runtime.enable');
    await waitFor('!!window.fixture');
    // Compare actual compiler outputs before Vega or the page runtime patch them.
    const graphs = await evaluate(`Object.fromEntries(Object.entries(fixture.specs)
        .map(([name, spec]) => [name, vegaLite.compile(spec).spec]))`);
    const native = await evaluate('fixture.graphs');
    if (native.region) assert.deepEqual(graphs, native);

    for (const op of ['regression', 'loess']) {
        const transforms = graphs[op].data.flatMap(d => d.transform || []).filter(t => t.type === op);
        assert.deepEqual(transforms.map(t => t.as), [['a\\b', 'y']]);
        const values = await evaluate(`(async () => {
            const spec = vegaLite.compile(fixture.specs.${op}).spec;
            const view = new vega.View(vega.parse(spec), {renderer: 'none'});
            await view.runAsync();
            const rows = view.data(spec.marks[0].from.data);
            view.finalize();
            return rows;
        })()`);
        assert.equal(values.length, op === 'loess' ? 10 : 2);
        for (const [i, row] of values.entries()) {
            const x = op === 'loess' ? i + 1 : 1 + 9 * i;
            assert.ok(Math.abs(row['a\\b'] - x) < 1e-8 && Math.abs(row.y - (2*x + 1)) < 1e-8,
                op + ' incorrect fitted point: ' + JSON.stringify(row));
        }
    }

    await evaluate("AoV.embed('plot', fixture.specs.region, {renderer:'svg', actions:false}).then(() => true)");
    async function checkState(selected) {
        const state = await evaluate('(' + snapshot + ')()');
        assert.equal(state.selected, selected);
        assert.deepEqual(state.highlighted, selected ? [[2, 8]] : []);
        assert.deepEqual(state.saved, state.live);
        assert.deepEqual(state.live.opacity, selected ? [1, 0.3] : [0.3, 0.3]);
        assert.ok(selected ? state.length > 200 : state.length === 0, state.live.d);
        return state;
    }
    const start = await checkState(0);
    assert.equal(start.live.d, '');
    const mouse = (type, x, y, buttons, clickCount = 0) => command('Input.dispatchMouseEvent', {
        type, x: start.x + x, y: start.y + y, button: buttons || clickCount ? 'left' : 'none',
        buttons, clickCount
    });
    await mouse('mouseMoved', 20, 20, 0);
    await mouse('mousePressed', 20, 20, 1, 1);
    for (const [x, y] of [[100, 20], [100, 100], [20, 100], [20, 20]])
        await mouse('mouseMoved', x, y, 1);
    await mouse('mouseReleased', 20, 20, 0, 1);
    await checkState(1);
    for (const count of [1, 2]) {
        await mouse('mousePressed', 150, 150, 1, count);
        await mouse('mouseReleased', 150, 150, 0, count);
    }
    await checkState(0);
    assert.deepEqual(errors, []);
    console.log('Lasso selected only (2, 8), then cleared. Live and saved paths valid.',
        'Browser vs CLI graphs:', Object.keys(native));
});
