// A plot that scrolls in its `.aov-plot-area` is a named tab stop for exactly
// as long as it scrolls. Headless virtual time delivers ResizeObserver
// notifications after load unreliably (fit_width.js), so the driver calls
// `AoV._syncScrollFrame` the way the observer does.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
    async function ready(id, previous) {
        for (let i = 0; i < 300; i++) {
            const view = AoV.views[id];
            if (view && view !== previous && !AoV._inFlight[id]) return view;
            await pause(10);
        }
        throw new Error(id + ': embed did not complete');
    }
    const el = id => document.getElementById(id);
    const area = id => el(id).closest('.aov-plot-area');
    const expectStop = (id, name, when) => {
        const a = area(id);
        check(a.getAttribute('tabindex') === '0', id + ' is no tab stop ' + when);
        check(a.getAttribute('role') === 'figure', id + ' has role ' + a.getAttribute('role') + ' ' + when);
        check(a.getAttribute('aria-label') === name, id + ' is named ' + a.getAttribute('aria-label') + ' ' + when);
    };
    const expectNoStop = (id, when) => {
        const a = area(id);
        ['tabindex', 'role', 'aria-label'].forEach(attr =>
            check(!a.hasAttribute(attr), id + ' keeps ' + attr + ' ' + when));
    };
    const rows = n => Array.from({length: n}, (_, i) => ({x: i, y: i}));
    const bars = extra => Object.assign({data: {values: rows(30)}, mark: 'bar', height: 60, encoding: {
        x: {field: 'x', type: 'ordinal'}, y: {field: 'y', type: 'quantitative'}}}, extra);
    try {
        const fixture = window.AOV_FIXTURE;
        for (const id of Object.keys(fixture.names)) await ready(id);
        for (const id of fixture.fits) await ready(id);

        // Under Pico a `[role=group]` is an inline-flex button row with a bottom
        // margin (the control proves Pico is on the page), so the tab stop's
        // role must leave the frame's layout alone.
        const control = document.createElement('div');
        control.setAttribute('role', 'group');
        document.body.append(control);
        check(getComputedStyle(control).display === 'inline-flex', 'Pico is not on the page');
        control.remove();
        for (const id of Object.keys(fixture.names)) {
            const style = getComputedStyle(area(id));
            check(style.display === 'block', id + ' displays as ' + style.display + ' once it is a tab stop');
            check(style.marginBottom === '0px', id + ' has a bottom margin of ' + style.marginBottom + ' once it is a tab stop');
        }

        // Named after what the reader knows the plot by, in the card's words.
        for (const [id, name] of Object.entries(fixture.names)) expectStop(id, name, 'when it scrolls');
        // A plot that fits adds no tab stop.
        for (const id of fixture.fits) expectNoStop(id, 'when it fits');

        // The spec's title in Vega-Lite's other spellings.
        const titled = el('sf-title-object');
        await AoV.embed('sf-title-object', bars({width: 900, title: {text: ['Two', 'lines']}}), {actions: false});
        await ready('sf-title-object');
        expectStop('sf-title-object', 'Scrollable plot: Two lines', 'with a multi-line title');
        check(titled.closest('.aov-plot-area').tabIndex === 0, 'the title object plot is out of the tab order');

        // A plot embedded straight into the frame (the explorer's #explorer-plot).
        await AoV.embed('sf-direct', bars({width: 900}), {actions: false});
        await ready('sf-direct');
        expectStop('sf-direct', 'Scrollable plot', 'embedded into the frame itself');

        // A plot outside any frame embeds as before.
        await AoV.embed('sf-frameless', bars({width: 900}), {actions: false});
        check(!!(await ready('sf-frameless')), 'a plot outside a frame did not embed');
        check(!AoV._scrollFrames['sf-frameless'], 'a plot outside a frame is watched');

        // The container decides: wide enough, the stop goes; narrow again, it is back.
        const sync = id => AoV._syncScrollFrame(id);
        const wrap = el('sf-wrap'), width = wrap.style.width;
        wrap.style.width = '1400px'; sync('sf-bare');
        expectNoStop('sf-bare', 'in a wide container');
        wrap.style.width = width; sync('sf-bare');
        expectStop('sf-bare', 'Scrollable plot', 'in a narrow container again');

        // A hidden frame scrolls nothing; shown again, it does.
        wrap.style.display = 'none'; sync('sf-bare');
        expectNoStop('sf-bare', 'while hidden');
        wrap.style.display = ''; sync('sf-bare');
        expectStop('sf-bare', 'Scrollable plot', 'shown again');

        // A frame that does not scroll is no stop, however wide its plot: a
        // page without aov.css, whose frame just lets the plot spill.
        const bare = area('sf-bare');
        bare.style.overflow = 'visible'; sync('sf-bare');
        expectNoStop('sf-bare', 'without a scrolling frame');
        bare.style.overflow = ''; sync('sf-bare');
        expectStop('sf-bare', 'Scrollable plot', 'with its scrolling frame again');

        // A sub-tolerance overshoot is no scrolling to speak of.
        const probe = area('sf-narrow');
        const child = document.createElement('div');
        child.style.width = (probe.clientWidth + 2) + 'px';
        child.style.height = '1px';
        probe.appendChild(child); sync('sf-narrow');
        check(probe.scrollWidth - probe.clientWidth === 2, 'the 2 px overshoot measured ' + (probe.scrollWidth - probe.clientWidth));
        expectNoStop('sf-narrow', 'at 2 px over');
        child.style.width = (probe.clientWidth + 3) + 'px'; sync('sf-narrow');
        expectStop('sf-narrow', 'Scrollable plot', 'at 3 px over');
        child.remove(); sync('sf-narrow');
        expectNoStop('sf-narrow', 'at no overshoot');

        // A plot that grows with its data becomes a stop; shrunk, it stops being one.
        await AoV.embed('sf-grow', {data: {name: 'table', values: rows(3)}, mark: 'bar', height: 60,
            width: {step: 30}, encoding: {x: {field: 'x', type: 'ordinal'}, y: {field: 'y', type: 'quantitative'}}}, {actions: false});
        await ready('sf-grow');
        expectNoStop('sf-grow', 'with three bars');
        AoV.updateData('sf-grow', rows(40), 'table');
        await AoV.views['sf-grow'].runAsync();
        await pause(50);
        sync('sf-grow');
        expectStop('sf-grow', 'Scrollable plot', 'with forty bars');

        // The reader's focus survives a re-embed. A plot whose width follows its
        // data (a step-sized band scale) loading that data from a URL draws
        // nothing wide until it arrives, so its frame fits meanwhile. The driver
        // measures as the observer would, throughout the render. A page loads
        // each address once (0.2.141), so a re-embed of the same address has
        // its data at once; this loader names a fresh address on every load,
        // so the re-embed waits for its data as a plot given a new address does.
        let slowLoads = 0;
        const slowLoader = {
            load: () => new Promise(resolve => setTimeout(() => resolve(JSON.stringify(rows(30))), 150)),
            sanitize: uri => Promise.resolve({href: uri + '#load-' + (++slowLoads)}),
        };
        await AoV.embed('sf-slow', {data: {url: 'slow.json'}, mark: 'bar', height: 60, width: {step: 30},
            encoding: {x: {field: 'x', type: 'ordinal'}, y: {field: 'y', type: 'quantitative'}}},
            {actions: false, loader: slowLoader});
        await ready('sf-slow');
        expectStop('sf-slow', 'Scrollable plot', 'with data from a URL');
        const slow = area('sf-slow');
        const slowMask = () => { const s = getComputedStyle(slow); return s.maskImage || s.webkitMaskImage || 'none'; };
        check(/gradient/.test(slowMask()), 'sf-slow does not fade before it takes the focus: ' + slowMask());
        slow.focus();
        check(document.activeElement === slow, 'the frame takes the focus');
        // The focused frame drops its fade, so its focus ring is whole.
        check(slow.matches(':focus-visible'), 'the focused frame is not :focus-visible, so this checks nothing');
        check(slowMask() === 'none', 'the focused frame keeps its fade: ' + slowMask());
        const before = AoV.views['sf-slow'];
        const again = AoV._reembeds['sf-slow']();
        let duringRender = 0, fitted = 0;
        while (AoV._inFlight['sf-slow']) {
            duringRender++;
            if (slow.scrollWidth - slow.clientWidth <= 2) fitted++;
            sync('sf-slow');
            await pause(5);
        }
        await again;
        await ready('sf-slow', before);
        check(duringRender > 0, 'the re-embed was never seen in flight');
        check(fitted > 0, 'the frame never fitted during the re-embed, so this exercised nothing');
        check(document.activeElement === slow, 'focus moved to ' + document.activeElement.tagName + ' after a re-embed');
        expectStop('sf-slow', 'Scrollable plot', 'after a re-embed');

        // The edges a frame continues past fade out (aov.css), so a cut plot
        // never looks complete, whatever the pointer; the attribute follows the
        // reader's scroll. Headless virtual time fires no `scroll` event, so the
        // driver dispatches the one the browser would.
        const edges = id => area(id).getAttribute('data-aov-continues');
        const mask = a => { const s = getComputedStyle(a); return s.maskImage || s.webkitMaskImage || 'none'; };
        const faded = a => /gradient/.test(mask(a));
        // A faded frame contains its paint, so the mask changes nothing drawn
        // after it (snag `fade-mask-change-9f7580c5`: a caption at opacity .85
        // under a faded map lost its subpixel text smoothing in Chromium).
        const contains = (a, v) => getComputedStyle(a).contain.split(' ').includes(v);
        const scrollTo = (a, x) => { a.scrollLeft = x; a.dispatchEvent(new Event('scroll')); };
        const fb = area('sf-bare'), over = fb.scrollWidth - fb.clientWidth;
        sync('sf-bare');
        check(edges('sf-bare') === 'right' && faded(fb), 'at the start sf-bare continues past ' + edges('sf-bare') + ', masked ' + mask(fb));
        scrollTo(fb, over / 2);
        check(edges('sf-bare') === 'left right' && faded(fb), 'midway sf-bare continues past ' + edges('sf-bare'));
        scrollTo(fb, over);
        check(edges('sf-bare') === 'left' && faded(fb), 'at the end sf-bare continues past ' + edges('sf-bare'));
        scrollTo(fb, 0);
        check(edges('sf-bare') === 'right', 'back at the start sf-bare continues past ' + edges('sf-bare'));
        for (const id of Object.keys(fixture.names)) check(edges(id) === 'right' && faded(area(id)), id + ' continues past ' + edges(id) + ' when it scrolls');
        for (const id of Object.keys(fixture.names)) check(contains(area(id), 'paint'), id + ' fades without paint containment: ' + getComputedStyle(area(id)).contain);
        for (const id of fixture.fits) check(!area(id).hasAttribute('data-aov-continues') && !faded(area(id)), id + ' fades although it fits');
        for (const id of fixture.fits) check(getComputedStyle(area(id)).contain === 'none', id + ' fits but has containment ' + getComputedStyle(area(id)).contain);
        wrap.style.width = '1400px'; sync('sf-bare');
        check(!fb.hasAttribute('data-aov-continues') && !faded(fb), 'sf-bare fades in a wide container');
        wrap.style.width = width; sync('sf-bare');
        check(edges('sf-bare') === 'right', 'sf-bare in a narrow container again continues past ' + edges('sf-bare'));
        fb.style.overflow = 'visible'; sync('sf-bare');
        check(!fb.hasAttribute('data-aov-continues'), 'a frame that does not scroll fades');
        fb.style.overflow = ''; sync('sf-bare');
        // Right to left, a frame starts at its right end and continues past its left.
        const rtl = area('sf-rtl'), rtlOver = rtl.scrollWidth - rtl.clientWidth;
        sync('sf-rtl');
        check(rtlOver > 2 && edges('sf-rtl') === 'left', 'right to left, at the start it continues past ' + edges('sf-rtl'));
        scrollTo(rtl, -rtlOver);
        check(edges('sf-rtl') === 'right', 'right to left, at the end it continues past ' + edges('sf-rtl'));
        // A data table's frame fades the same way.
        const tableHost = document.createElement('div');
        tableHost.style.width = '300px';
        tableHost.innerHTML = '<table><tr><td style="min-width: 900px">wide</td></tr></table>';
        document.body.append(tableHost);
        AoV._frameTables(tableHost);
        const tf = tableHost.querySelector('.aov-table-frame');
        check(tf && tf.getAttribute('data-aov-continues') === 'right' && faded(tf), 'a wide table\'s frame continues past ' + (tf && tf.getAttribute('data-aov-continues')));
        // Faded, it keeps the inline-size containment that leaves the page its width.
        check(tf && contains(tf, 'paint') && contains(tf, 'inline-size'), 'a faded table frame contains ' + (tf && getComputedStyle(tf).contain));
        tableHost.style.cssText = 'display: grid; grid-template-columns: auto 100px; width: 400px';
        tableHost.append(document.createElement('div'));
        AoV._syncFrameEdges(tf);
        check(tf.clientWidth === 300 && tf.getAttribute('data-aov-continues') === 'right', 'in an auto grid column a faded table frame is ' + tf.clientWidth + ' px wide, continuing past ' + tf.getAttribute('data-aov-continues'));
        tableHost.remove();
        // The saved card measures its own scroll position.
        let saved = null;
        const trigger = AoV._triggerDownload;
        AoV._triggerDownload = function (text) { saved = text; };
        try { await AoV.downloadPlotHtml('sf-en', 'saved'); } finally { AoV._triggerDownload = trigger; }
        const savedDoc = new DOMParser().parseFromString(saved || '', 'text/html');
        check(!!savedDoc.querySelector('.aov-plot-area'), 'the saved card has no plot frame');
        check(!savedDoc.querySelector('[data-aov-continues]'), 'the saved card keeps the live frame\'s faded edges');
        check(edges('sf-en') === 'right', 'saving the card changed the live frame to ' + edges('sf-en'));

        // The captioned bars have automatic y zoom. Vega targets the item
        // picked on the last pointer move. Synthetic wheels cannot scroll
        // the frame, but they must leave the browser free to do so.
        const view = AoV.views['sf-en'], canvas = el('sf-en').querySelector('canvas.marks');
        const box = canvas.getBoundingClientRect();
        const at = {bubbles: true, cancelable: true, clientX: box.left + 150, clientY: box.top + box.height / 2};
        canvas.dispatchEvent(new PointerEvent('pointermove', at));
        canvas.dispatchEvent(new MouseEvent('mousemove', at));
        await view.runAsync();
        async function wheel(deltaX, deltaY, zoom, ctrlKey = false) {
            const label = `wheel (${deltaX}, ${deltaY}), ctrl=${ctrlKey}`;
            const selection = JSON.stringify(view.signal('grid'));
            const domain = view.scale('y').domain();
            const event = new WheelEvent('wheel', {...at, deltaX, deltaY, ctrlKey});
            canvas.dispatchEvent(event);
            const cancelled = event.defaultPrevented;
            await view.runAsync();
            check(cancelled === zoom, label + ' cancelled=' + cancelled);
            check(view.scale('y').domain().some((v, i) => v !== domain[i]) === zoom, label + ' wrong y zoom');
            // Even a factor-one zoom would set the selection and clip marks.
            if (!zoom) check(JSON.stringify(view.signal('grid')) === selection, label + ' changed the selection');
        }
        await wheel(2100, 0, false);
        await wheel(-250, 10, false);
        await wheel(0, -240, true);
        await wheel(250, -10, false);  // preserve a prior zoom
        await wheel(-120, -120, true);
        await wheel(250, -10, true, true);  // pinch

        // Teardown drops the observer; the frame's words stay with the DOM.
        const ro = AoV._scrollFrames['sf-narrow'];
        check(ro instanceof ResizeObserver, 'sf-narrow has no observer');
        AoV.dispose('sf-narrow');
        check(!AoV._scrollFrames['sf-narrow'], 'dispose kept the observer');
    } catch (error) {
        failures.push(error.stack || String(error));
    }
    const result = document.createElement('pre');
    result.id = 'aov-scroll-frame-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.append(result);
    document.title = failures.length ? 'FAIL' : 'PASS';
})();
