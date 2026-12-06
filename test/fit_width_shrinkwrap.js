// A fitted plot whose container grows with its content (an auto-layout table
// cell, like a master/detail row's `<td colspan>`) settles at the room the
// container offers: its own render never widens the budget it is sized from.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
    // The regression re-embedded without ever yielding the main thread; cap
    // the embeds so it fails this item instead of hanging the suite.
    const embeds = {};
    const embed = window.vegaEmbed;
    window.vegaEmbed = function (selector, spec, opts) {
        const id = selector.slice(1);
        embeds[id] = (embeds[id] || 0) + 1;
        if (embeds[id] === 21) failures.push(id + ': unbounded re-embed loop (stopped at 20 embeds)');
        if (embeds[id] > 20) return Promise.reject(new Error(id + ': unbounded re-embed loop'));
        return embed(selector, spec, opts);
    };
    async function ready(id, previous) {
        for (let i = 0; i < 300; i++) {
            const view = AoV.views[id];
            if (view && view !== previous && !AoV._inFlight[id]) return view;
            await pause(10);
        }
        throw new Error(id + ': embed did not complete');
    }
    // An htmx swap: insert the fragment, then run its scripts.
    function swapIn(target, template) {
        target.innerHTML = document.getElementById(template).innerHTML;
        target.querySelectorAll('script').forEach(old => {
            const script = document.createElement('script');
            script.textContent = old.textContent;
            old.replaceWith(script);
        });
    }
    const canvasWidth = id => document.querySelector('#' + id + ' canvas').clientWidth;
    const areaWidth = id => document.getElementById(id).parentElement.clientWidth;

    try {
        swapIn(document.getElementById('sw-cell'), 'sw-detail');
        swapIn(document.getElementById('sw-near-cell'), 'sw-near-plot');
        swapIn(document.getElementById('sw-over-cell'), 'sw-over-plot');
        for (const id of ['sw-half-a', 'sw-half-b', 'sw-full', 'sw-near', 'sw-over']) await ready(id);
        await pause(600);

        // Before, each post-embed correction re-measured the cell its own
        // overshooting paint had just widened, opened a new sizing regime and
        // re-embedded again: a promise chain that grew the plots without end
        // and starved the page (snag rendered-layered-13357461).
        // A first paint 2px past its budget is corrected like any other
        // overshoot (sw-near): it fits its 600px table, which keeps its width.
        // Before, a 2px tolerance left it 602px wide, widening the table and
        // scrolling its frame (snag fitted-figure-2p-068e80f3).
        const table = document.getElementById('sw-table');
        check(table.offsetWidth === 900, 'detail table grew to ' + table.offsetWidth + 'px (its wrapper is 900px)');
        for (const id of ['sw-half-a', 'sw-half-b', 'sw-full', 'sw-near']) {
            check(embeds[id] <= 2, id + ' embedded ' + embeds[id] + ' times (one sizing, at most one correction)');
            check(canvasWidth(id) <= areaWidth(id),
                id + ' canvas ' + canvasWidth(id) + 'px overflows its ' + areaWidth(id) + 'px frame');
            check(canvasWidth(id) > areaWidth(id) - 40,
                id + ' canvas ' + canvasWidth(id) + 'px does not fill its ' + areaWidth(id) + 'px frame');
        }

        // A resize re-embed in an unchanged container is a fixpoint: the
        // corrected width again, with no second correction.
        for (const id of ['sw-half-a', 'sw-half-b', 'sw-full', 'sw-near']) {
            const before = AoV.views[id], width = canvasWidth(id), count = embeds[id];
            check(AoV._resizeReembed(id) === true, id + ' declined to re-embed on resize');
            await ready(id, before);
            await pause(300);
            check(canvasWidth(id) === width, id + ' resized from ' + width + 'px to ' + canvasWidth(id) + 'px');
            check(embeds[id] === count + 1, id + ' took ' + (embeds[id] - count) + ' embeds to re-embed once');
        }
        check(table.offsetWidth === 900, 'detail table grew to ' + table.offsetWidth + 'px on resize re-embeds');
        const nearCell = document.getElementById('sw-near-cell');
        check(nearCell.clientWidth === 600, 'the near-miss cell is ' + nearCell.clientWidth + 'px, not its table\'s 600px');

        // A plot too wide even at its 100px floor widens its 600px
        // auto-layout table. A budget measured with the plot in place then
        // grew it by the overshoot on every resize re-embed, and each growth
        // fired the ResizeObserver again (a re-embed every ~200ms, without end).
        const overCell = document.getElementById('sw-over-cell');
        const overWidth = canvasWidth('sw-over'), cellWidth = overCell.clientWidth;
        check(AoV.views['sw-over'].width() === 100,
            'the overflowing plot is ' + AoV.views['sw-over'].width() + 'px wide, not at its 100px floor');
        check(overWidth > 600 && cellWidth > 600,
            'the overflowing plot (' + overWidth + 'px) did not widen its 600px table (' + cellWidth + 'px): nothing to regress');
        for (let i = 0; i < 3; i++) {
            const before = AoV.views['sw-over'];
            AoV._resizeReembed('sw-over');
            await ready('sw-over', before);
        }
        check(canvasWidth('sw-over') === overWidth,
            'the overflowing plot grew from ' + overWidth + 'px to ' + canvasWidth('sw-over') + 'px over 3 resize re-embeds');
        check(overCell.clientWidth === cellWidth,
            'its cell grew from ' + cellWidth + 'px to ' + overCell.clientWidth + 'px over 3 resize re-embeds');
    } catch (error) {
        failures.push(error.stack || String(error));
    }
    const result = document.createElement('pre');
    result.id = 'aov-fit-width-shrinkwrap-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.append(result);
    document.title = failures.length ? 'FAIL' : 'PASS';
})();
