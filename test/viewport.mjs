import assert from 'node:assert/strict';
import {withPage} from './chrome.mjs';

// Real frames: scrolling, ResizeObserver and IntersectionObserver need to
// agree on a layout before the next assertion.
await withPage(async ({command, evaluate, waitFor, errors}) => {
    await command('Runtime.enable');
    await waitFor('window.AoV && !!AoV.views.eager && !!AoV.views["chart-1"]');
    await evaluate(`Object.assign(window, {
        plot: i => document.getElementById('chart-' + i),
        view: i => AoV.views['chart-' + i],
        domain: i => view(i).scale('y').domain(),
        go: i => plot(i).scrollIntoView({block:'center'}),
        frame: i => plot(i).parentElement,
        idle: () => !Object.keys(AoV._renderJobs).length,
        marks: () => document.querySelectorAll('[data-aov-viewport] .marks').length,
        count: () => Object.keys(AoV.views).length - 1
    }) && true`);
    const samples = [];
    async function visit(i) {
        await evaluate('go(' + i + ')');
        await waitFor('!!view(' + i + ') && idle()');
        const sample = await evaluate(`({
            live:count(), drawings:marks(), eager:!!AoV.views.eager, height:innerHeight,
            blank:[...document.querySelectorAll('[data-aov-viewport]')].filter(el => {
                const r = el.getBoundingClientRect();
                return AoV._els[el.dataset.aovViewport] && r.height && r.bottom > 0 && r.top < innerHeight && !el.querySelector('.marks');
            }).map(el => el.dataset.aovViewport)
        })`);
        assert.equal(sample.eager, true);
        assert.equal(sample.drawings, sample.live);
        assert.deepEqual(sample.blank, []);
        assert.ok(sample.live <= Math.ceil((sample.height + 800) / 600) + 2, JSON.stringify(sample));
        samples.push([i, sample.live]);
    }
    await visit(1);
    assert.deepEqual(await evaluate('domain(1)'), [0, 10]);
    const calendar = await evaluate('view(1).scale("x").domain().map(Number)');
    assert.deepEqual(calendar, [Date.UTC(2026, 0, 1), Date.UTC(2026, 0, 14)]);
    const height = await evaluate('frame(1).offsetHeight');
    assert.ok(await evaluate('frame(30).offsetHeight >= 500 && !view(30) && !view(32)'));
    await evaluate(`window.first = new WeakRef(view(1));
        window.bitmap = new WeakRef(plot(1).querySelector('canvas'));
        document.querySelector('[data-aov-intervals-for="chart-1"]').click()`);
    const point = {x: 400, y: 170};
    await command('Input.dispatchMouseEvent', {type:'mouseMoved', ...point});
    await command('Input.dispatchMouseEvent', {type:'mouseWheel', ...point, deltaX:0, deltaY:-300});
    await waitFor('domain(1)[1] - domain(1)[0] < 9.9 && idle()');
    const zoom = await evaluate('domain(1)');
    // Move the real pointer off the canvas so Blink can drop its wheel target.
    await command("Input.dispatchMouseEvent", {type:"mouseMoved", x:0, y:0});
    await visit(31);
    assert.ok(await evaluate('!view(1) && !view(32) && !plot(1).querySelector(".marks")'));
    assert.equal(await evaluate('frame(1).offsetHeight'), height);
    // Detached drawings and listeners must not keep the old view alive.
    await waitFor(`gc({type:'major', execution:'async'}).then(() => !first.deref() && !bitmap.deref())`);

    await evaluate('document.getElementById("section").hidden = false');
    await visit(32);
    assert.deepEqual(await evaluate('domain(32)'), [0, 10]);
    assert.ok(await evaluate('plot(32).closest("figure.captioned").textContent.includes("Daily values")'));
    await evaluate('document.getElementById("section").hidden = true');
    await waitFor('!view(32) && !plot(32).querySelector(".marks")');
    await evaluate('document.getElementById("section").hidden = false');
    await visit(32);
    await visit(63);
    await waitFor('!!AoV.views.legend');
    await evaluate(`AoV.views.legend.signal('legend_selection_g_legend','A').runAsync().then(() => true)`);
    const selection = 'AoV.views.legend.data("legend_selection_store").map(t => t.values[0])';
    assert.deepEqual(await evaluate(selection), ['A']);
    await evaluate(`window.oldTheme = AoV._themeKeys["chart-63"]; document.documentElement.dataset.theme = 'dark'`);
    await waitFor('AoV._themeKeys["chart-63"] !== oldTheme && idle()');
    assert.ok(await evaluate('!view(1) && !view(32)'));
    assert.deepEqual(await evaluate(selection), ['A']);
    await command('Emulation.setDeviceMetricsOverride', {width:980, height:2400, deviceScaleFactor:1, mobile:false});
    await visit(1);
    assert.deepEqual(await evaluate('domain(1)'), zoom);
    assert.deepEqual(await evaluate('view(1).scale("x").domain().map(Number)'), calendar);
    assert.ok(await evaluate(`view(1).signal(AoV._INTERVALS) === false &&
        document.querySelectorAll('[data-aov-intervals-for="chart-1"]').length === 1`));
    assert.ok(await evaluate('frame(1).scrollWidth <= frame(1).clientWidth + 2'));
    assert.equal(await evaluate('AoV._themeKeys["chart-1"]'), await evaluate('AoV._themeKeys.eager'));
    await evaluate(`plot(1).querySelector('canvas').dispatchEvent(new MouseEvent('dblclick',
        {bubbles:true, clientX:400, clientY:170}))`);
    await waitFor('domain(1)[0] === 0 && domain(1)[1] === 10');
    // First visits at this taller viewport replace new estimates with measurements.
    for (const i of [32, 63, 1]) await visit(i);
    const total = await evaluate('document.documentElement.scrollHeight');
    for (const i of [32, 63, 1, 32, 63, 1]) await visit(i);
    assert.equal(await evaluate('document.documentElement.scrollHeight'), total);
    assert.deepEqual(await evaluate('domain(1)'), [0, 10]);
    await visit(63);
    assert.deepEqual(await evaluate(selection), ['A']);

    // Let an embed resolve after its figure has already left the viewport.
    await evaluate(`window.originalEmbed = vegaEmbed;
        window.vegaEmbed = (sel, ...args) => {
            const result = originalEmbed(sel, ...args);
            return sel !== '#chart-45' ? result : result.then(r => new Promise(resolve => {
                window.finishLate = () => resolve(r);
            }));
        };
        go(45)`);
    await waitFor('!!window.finishLate');
    await evaluate('go(1)');
    await waitFor('!!view(1) && !plot(45).querySelector(".marks")');
    await evaluate('finishLate(); delete window.finishLate; window.vegaEmbed = originalEmbed; true');
    await waitFor('idle()');
    assert.ok(await evaluate('!view(45) && !plot(45).querySelector(".marks")'));
    await visit(45);

    // Explicit disposal, removal and a same-id replacement of a sleeping plot.
    await evaluate(`AoV.disposeWithin(frame(40)); frame(41).remove();
        const copy = frame(42).cloneNode(true);
        frame(42).replaceWith(copy);
        const script = document.createElement('script');
        script.textContent = copy.querySelector('script').textContent;
        copy.querySelector('script').replaceWith(script)`);
    await visit(42);
    assert.ok(await evaluate('!view(40) && !AoV._els["chart-41"] && !AoV._els["chart-40"]'));

    // At 390 px these six panels will stack. Recalculate before intersection,
    // including on reveal, without drawing or disturbing the stored spec.
    await evaluate(`Object.assign(window, {
        area: id => document.getElementById(id).parentElement,
        card: id => area(id).closest('article'),
        initial: id => Number(card(id).dataset.initial),
        resize: (id, w) => card(id).style.width = w + 'px',
        reserved: id => area(id).offsetHeight
    }) && true`);
    const narrow = await evaluate("reserved('automatic')");
    assert.ok(narrow > 6 * 120);
    assert.equal(await evaluate("reserved('authored')"), 0);
    await evaluate("card('authored').hidden = false; resize('automatic', 1500)");
    await waitFor("reserved('authored') > 720 && reserved('automatic') < initial('automatic')");
    // Three authored columns fit at the readable minimum even when an
    // automatic wrap would use only two. The two rows still need the
    // second set of labels omitted by plot_size.
    await evaluate("resize('authored', 530); resize('automatic', 390)");
    await waitFor("reserved('authored') < initial('authored') + 80 && reserved('automatic') > 720");
    assert.ok(await evaluate("reserved('authored') > initial('authored')"));
    assert.equal(await evaluate("reserved('automatic')"), narrow);
    assert.equal(await evaluate("AoV._cur.authored.spec.columns"), 3);
    await evaluate("resize('authored', 390)");
    await waitFor("reserved('authored') > 720");

    // Even in one column, category labels can turn upright on every row.
    const upright = await evaluate("reserved('categories')");
    await evaluate("resize('categories', 800)");
    await waitFor("reserved('categories') < " + (upright - 100));
    await evaluate("resize('categories', 390)");
    await waitFor("reserved('categories') === " + upright);

    const jumps = [];
    for (const id of ['automatic', 'authored', 'columns', 'fixed', 'categories', 'panels']) {
        await evaluate(`window.current = '${id}'; window.target = document.getElementById('after-' + current); true`);
        assert.ok(await evaluate("!AoV.views[current] && !area(current).querySelector('.marks')"));
        const before = await evaluate("reserved(current)");
        await evaluate("location.hash = target.id");
        await waitFor("!!AoV.views[current] && idle()");
        const [after, top, cols] = await evaluate(`[reserved(current), target.getBoundingClientRect().top,
            AoV._computedWidths[current].nCols]`);
        jumps.push({id, before, after, top, cols});
        assert.equal(cols, 1, JSON.stringify(jumps));
        assert.ok(Math.abs(before - after) < 80 && Math.abs(top) < 80, JSON.stringify(jumps));
        assert.equal(await evaluate("area(current).style.minHeight"), '');
        await evaluate("go(1)");
        await waitFor("!AoV.views[current] && !!view(1) && idle()");
        assert.equal(await evaluate("reserved(current)"), after);
    }
    // After a draw, the actual measured height wins over the estimator.
    await evaluate("resize('automatic', 1500)");
    await visit(31);
    assert.equal(await evaluate("reserved('automatic')"), jumps[0].after);
    assert.equal(await evaluate('document.querySelectorAll("[role=alert]").length'), 0);
    assert.deepEqual(errors, []);
    console.log("viewport checks passed", JSON.stringify({samples, jumps}));
}, ['--js-flags=--expose-gc']);
