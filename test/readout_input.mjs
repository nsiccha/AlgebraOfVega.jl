// The readout by finger and by arrow keys (see readout_input.jl), with the
// touches, keys and mouse input Chrome itself makes over DevTools.
import {withPage} from './chrome.mjs';

const failures = [];
let checks = 0;
const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
const pause = ms => new Promise(resolve => setTimeout(resolve, ms));

await withPage(async ({command, evaluate, waitFor, key, errors}) => {
    const ids = ['ri-lines', 'ri-points', 'ri-facets', 'ri-bins', 'ri-wide', 'ri-brush', 'ri-off'];
    async function load() {
        await waitFor(`window.AoV && ${JSON.stringify(ids)}.every(id => AoV.views[id] && !AoV._inFlight[id])`);
        await evaluate(`(() => {
            const shown = e => e && e.getBoundingClientRect().height > 0 && getComputedStyle(e).visibility !== 'hidden';
            window.el = id => document.getElementById(id);
            window.frameOf = id => el(id).closest('.aov-plot-area');
            // The one readout or tooltip on the page.
            window.seen = () => [...document.querySelectorAll('.aov-readout, #vg-tooltip-element.visible')].filter(shown)
                .map(e => (e.className === 'aov-readout' ? '' : 'tooltip ') + e.innerText.trim().replace(/\\s+/g, ' ')).join(' + ');
            // What a drag or a brush on the plot would change.
            window.selection = id => JSON.stringify(AoV.views[id].getState({data: () => false,
                signals: n => /^(grid|brush)/.test(n || '')}).signals);
            window.told = []; window.clicks = [];
            document.addEventListener('htmxo:link', e => told.push(e.detail.key));
            document.addEventListener('aov:click', e => clicks.push(e.detail.datum));
        })()`);
    }
    // The plot area of a plot (its first panel) in client coordinates.
    async function plot(id) {
        await evaluate(`el('${id}').scrollIntoView({block: 'center', behavior: 'instant'})`);
        await pause(80);
        return evaluate(`(() => {
            const v = AoV.views['${id}'], f = AoV._readoutFrame(v), s = AoV._readoutScopes(v, AoV._readouts['${id}'].plan || {})[0];
            told.length = clicks.length = 0;
            return {x: f.left + s.x, y: f.top + s.y, w: s.width, h: s.height, page: scrollY, frame: frameOf('${id}').scrollLeft, selection: selection('${id}')};
        })()`);
    }
    const seen = () => evaluate('seen()');
    const touch = (type, ...touchPoints) => command('Input.dispatchTouchEvent', {type, touchPoints});
    async function drag(from, to) {
        await touch('touchStart', from);
        await pause(30);
        for (let k = 1; k <= 10; k++) {
            await touch('touchMove', {x: from.x + (to.x - from.x) * k / 10, y: from.y + (to.y - from.y) * k / 10});
            await pause(16);
        }
    }
    async function lift() { await touch('touchEnd'); await pause(80); }
    async function tap(p) { await touch('touchStart', p); await pause(40); await lift(); await pause(80); }
    const keys = {ArrowRight: 39, ArrowLeft: 37, Home: 36, End: 35, Escape: 27};
    async function press(name) { await key(name, keys[name]); return seen(); }

    await command('Emulation.setDeviceMetricsOverride', {width: 390, height: 844, deviceScaleFactor: 2, mobile: true});
    await command('Emulation.setTouchEmulationEnabled', {enabled: true, maxTouchPoints: 2});
    await command('Page.reload');
    await pause(200);
    await load();

    // --- A finger on lines ---
    let p = await plot('ri-lines'), at = (u, v = 0.5) => ({x: p.x + p.w * u, y: p.y + p.h * v});
    await drag(at(0.6), at(0.4));
    let text = await seen();
    check(text === 'Year: 2004 A: 16 B: 7', 'sliding sideways shows ' + text);
    check(await evaluate(`selection('ri-lines')`) === p.selection, 'sliding sideways pans the axes');
    check(await evaluate('scrollY') === p.page, 'sliding sideways scrolls the page');
    let told = await evaluate('told');
    check(told.length > 1 && told.at(-1) === '2004', 'sliding sideways tells the link group ' + JSON.stringify(told));
    // Past the axis the finger holds the first x.
    await touch('touchMove', {x: 2, y: at(0).y + 60});
    await pause(40);
    text = await seen();
    check(text === 'Year: 2000 A: 20 B: 5', 'sliding past the axis shows ' + text);
    await lift();
    check(await seen() === '', 'the readout stays after the finger lifts: ' + await seen());
    told = await evaluate('told');
    check(told.at(-1) === null, 'lifting the finger leaves the link group at ' + told.at(-1));

    p = await plot('ri-lines');
    await drag(at(0.5, 0.8), at(0.5, 0.2));
    check(await seen() === '', 'an upward swipe shows ' + await seen());
    await lift();
    let moved = await evaluate('scrollY') - p.page;
    check(moved > 40, 'an upward swipe scrolls the page by ' + moved);

    // A second finger ends a slide.
    p = await plot('ri-lines');
    await drag(at(0.6), at(0.4));
    await touch('touchStart', at(0.4), at(0.8));
    await pause(40);
    check(await seen() === '', 'a second finger leaves ' + await seen());
    await lift();

    // --- Taps ---
    p = await plot('ri-lines');
    await tap(at(0.7, 0.03));
    text = await seen();
    check(text === 'Year: 2007 A: 13 B: 8.5', 'a tap on empty plot space shows ' + text);
    await tap(at(0.2, 0.97));
    check(await seen() === 'Year: 2002 A: 18 B: 6', 'a tap elsewhere shows ' + await seen());
    await tap({x: 200, y: 20});
    check(await seen() === '', 'a tap outside the plot leaves ' + await seen());
    p = await plot('ri-lines');
    await tap(at(0.7, 0.03));
    await drag(at(0.5, 0.6), at(0.5, 0.4));
    check(await seen() === '', 'an upward swipe after a tap leaves ' + await seen());
    await lift();

    // A mark keeps its tooltip on a tap and its click on a long press.
    p = await plot('ri-points');
    const mark = await evaluate(`(() => {
        const id = 'ri-points', v = AoV.views[id], plan = AoV._readouts[id].plan, f = AoV._readoutFrame(v);
        const c = AoV._readoutItems(plan, AoV._readoutScopes(v, plan)[0]).find(c => c.value === 2);
        return {x: f.left + c.x, y: f.top + c.item.y};
    })()`);
    await tap(mark);
    text = await seen();
    check(/^tooltip .*4/.test(text), 'a tap on a point shows ' + text);
    check(await evaluate('clicks.length') === 0, 'a tap on a point clicks it');
    await tap({x: 200, y: 20});
    await touch('touchStart', mark);
    await pause(700);
    check(await evaluate('clicks.length') === 1, 'a long press on a point clicks ' + await evaluate('clicks.length') + ' times');
    await lift();
    await tap({x: 200, y: 20});
    check(await seen() === '', 'a tap outside after a long press leaves ' + await seen());
    p = await plot('ri-points');
    await drag(at(0.3), at(0.5));
    text = await seen();
    check(/^Group: 3 .*2$/.test(text), 'sliding over points shows ' + text);
    await lift();

    // --- Gestures that already mean something keep it ---
    p = await plot('ri-wide');
    await drag({x: 300, y: p.y + p.h / 2}, {x: 120, y: p.y + p.h / 2});
    check(await seen() === '', 'swiping a wide plot shows ' + await seen());
    await lift();
    moved = await evaluate(`frameOf('ri-wide').scrollLeft`) - p.frame;
    check(moved > 100, 'swiping a wide plot scrolls its frame by ' + moved);
    p = await plot('ri-wide');
    await tap({x: 200, y: p.y + 4});
    check(/^Year: /.test(await seen()), 'a tap on a wide plot shows ' + await seen());
    await tap({x: 200, y: 20});
    const action = id => evaluate(`el('${id}').style.touchAction`);
    check(await action('ri-wide') === '' && await action('ri-brush') === '' && await action('ri-off') === '',
        'touch-action is set on a wide, brushed or readout-free plot');
    check(await action('ri-lines') === 'pan-y pinch-zoom', 'ri-lines has touch-action ' + await action('ri-lines'));
    // A page the reader zoomed into pans under a sideways swipe.
    await command('Emulation.setPageScaleFactor', {pageScaleFactor: 2});
    await pause(150);
    check(await action('ri-lines') === '', 'zoomed in, ri-lines has touch-action ' + await action('ri-lines'));
    await plot('ri-lines');
    const left = await evaluate('visualViewport.pageLeft');
    await drag({x: 330, y: 422}, {x: 90, y: 422});
    check(await seen() === '', 'swiping a zoomed page shows ' + await seen());
    await lift();
    moved = await evaluate('visualViewport.pageLeft') - left;
    check(moved > 40, 'swiping a zoomed page moves it by ' + moved);
    await command('Emulation.setPageScaleFactor', {pageScaleFactor: 1});
    await pause(150);
    check(await action('ri-lines') === 'pan-y pinch-zoom', 'zoomed out again, ri-lines has touch-action ' + await action('ri-lines'));

    // --- The keyboard, on a desktop page ---
    await command('Emulation.setTouchEmulationEnabled', {enabled: false});
    await command('Emulation.setDeviceMetricsOverride', {width: 1000, height: 900, deviceScaleFactor: 1, mobile: false});
    await command('Page.reload');
    await pause(200);
    await load();
    const attrs = id => evaluate(`['role', 'aria-label', 'aria-description', 'tabindex'].map(a => el('${id}').getAttribute(a))`);
    const en = 'The left and right arrow keys read out the values';
    const same = (got, want, what) => check(JSON.stringify(got) === JSON.stringify(want), what + ': ' + JSON.stringify(got));
    same(await attrs('ri-lines'), ['graphics-document', 'AoV plot', en, '0'], 'ri-lines');
    same(await attrs('ri-wide'), ['graphics-document', 'A wide plot', en, '0'], 'ri-wide');
    same(await attrs('ri-points'), ['graphics-document', 'Punkte', 'Die Pfeiltasten links und rechts lesen die Werte ab', '0'], 'ri-points');
    same((await attrs('ri-off')).slice(2), [null, null], 'ri-off, without a readout');

    async function focus(id) { const q = await plot(id); await evaluate(`el('${id}').focus()`); return q; }
    p = await focus('ri-lines');
    check(await evaluate(`document.activeElement === el('ri-lines') && getComputedStyle(el('ri-lines')).outlineStyle`) === 'solid',
        'the focused plot shows no focus ring');
    check(await seen() === '', 'focus alone shows ' + await seen());
    for (const [name, want] of [['ArrowRight', 'Year: 2000 A: 20 B: 5'], ['ArrowRight', 'Year: 2001 A: 19 B: 5.5'],
        ['ArrowRight', 'Year: 2002 A: 18 B: 6'], ['ArrowLeft', 'Year: 2001 A: 19 B: 5.5'], ['Home', 'Year: 2000 A: 20 B: 5'],
        ['ArrowLeft', 'Year: 2000 A: 20 B: 5'], ['End', 'Year: 2010 A: 10 B: 10'], ['ArrowRight', 'Year: 2010 A: 10 B: 10'],
        ['Escape', ''], ['ArrowLeft', 'Year: 2010 A: 10 B: 10']]) {
        text = await press(name);
        check(text === want, name + ' on the lines shows ' + text + ', not ' + want);
    }
    told = await evaluate('told');
    check(JSON.stringify(told.slice(0, 3)) === '["2000","2001","2002"]', 'the arrow keys tell the link group ' + JSON.stringify(told));
    check(await evaluate('scrollY') === p.page, 'the keys scroll the page');
    await evaluate('document.activeElement.blur()');
    check(await seen() === '', 'leaving the plot leaves ' + await seen());
    // The first Escape hides the readout and reaches nothing else; the next
    // one is the page's.
    await evaluate(`window.escapes = 0; document.addEventListener('keydown', e => { if (e.key === 'Escape') escapes++; })`);
    await focus('ri-lines');
    await press('ArrowRight');
    await press('Escape');
    check(await evaluate('escapes') === 0, 'the Escape that hides the readout reaches the page');
    await press('Escape');
    check(await evaluate('escapes') === 1, 'an Escape with no readout does not reach the page');
    // Keys go on from the x the mouse shows.
    const mouse = (type, x, y, rest = {}) => command('Input.dispatchMouseEvent', {type, x, y, button: 'none', buttons: 0, ...rest});
    p = await focus('ri-lines');
    await mouse('mouseMoved', p.x + p.w * 0.5, p.y + 5);
    await pause(50);
    check(await seen() === 'Year: 2005 A: 15 B: 7.5', 'the mouse shows ' + await seen());
    check(await press('ArrowRight') === 'Year: 2006 A: 14 B: 8', 'a key after the mouse shows ' + await seen());
    // A re-embed (theme, resize) keeps the reader's focus and place.
    await evaluate(`Promise.resolve(AoV._reembeds['ri-lines']()).then(() => true)`);
    await waitFor(`!AoV._inFlight['ri-lines']`);
    check(await evaluate(`document.activeElement === el('ri-lines')`), 'a re-embed takes the focus');
    check(await press('ArrowRight') === 'Year: 2007 A: 13 B: 8.5', 'a key after a re-embed shows ' + await seen());
    await mouse('mouseMoved', 5, 5);
    // A mouse still pans by dragging.
    p = await plot('ri-lines');
    const held = {button: 'left', buttons: 1, clickCount: 1};
    await mouse('mouseMoved', p.x + 200, p.y + 100);
    await mouse('mousePressed', p.x + 200, p.y + 100, held);
    await mouse('mouseMoved', p.x + 170, p.y + 100, held);
    await mouse('mouseMoved', p.x + 200 - p.w / 5, p.y + 100, held);
    await mouse('mouseReleased', p.x + 200 - p.w / 5, p.y + 100, {button: 'left', clickCount: 1});
    await pause(80);
    check(await evaluate(`selection('ri-lines')`) !== p.selection, 'a mouse drag no longer pans');
    // The panned plot starts at 2002, and so do the keys.
    await mouse('mouseMoved', 5, 5);
    await focus('ri-lines');
    text = await press('ArrowRight');
    check(text === 'Year: 2002 A: 18 B: 6', '→ on a panned plot starts at ' + text);

    await focus('ri-points');
    const steps = [];
    for (let i = 0; i < 4; i++) steps.push((await press('ArrowRight')).split(' ')[1]);
    same(steps, ['1', '2', '3', '6'], '→ over the points');
    // A panel's end leads on to the next panel, and back.
    await focus('ri-facets');
    const walk = [];
    for (const name of ['End', 'ArrowRight', 'ArrowLeft', 'End', 'ArrowRight', 'Home']) walk.push((await press(name)).replace(/ Value/, ''));
    same(walk, ['Year: 2010: 10', 'Year: 2000: 5', 'Year: 2010: 10', 'Year: 2010: 10', 'Year: 2000: 5', 'Year: 2000: 5'], 'keys across panels');
    await focus('ri-bins');
    const dose = [];
    for (let i = 0; i < 5; i++) dose.push((await press('ArrowRight')).split(' ')[1]);
    same(dose, ['0.5', '0.75', '1–2', '2–3', '2–3'], '→ over a histogram and a curve');

    // A plot wider than its frame scrolls along with the keys.
    await evaluate(`frameOf('ri-wide').style.width = '400px'`);
    await pause(100);
    await focus('ri-wide');
    await press('ArrowRight');
    check(await evaluate(`frameOf('ri-wide').scrollLeft`) === 0, 'the first x scrolls the frame');
    await press('End');
    const box = await evaluate(`(() => { const rule = document.querySelector('#ri-wide .aov-readout-rule'), r = rule ? rule.getBoundingClientRect() : {}, f = frameOf('ri-wide').getBoundingClientRect();
        return {rule: r.left, left: f.left, right: f.right, moved: frameOf('ri-wide').scrollLeft}; })()`);
    check(box.moved > 300 && box.rule > box.left && box.rule < box.right, 'End on a wide plot: ' + JSON.stringify(box));

    // A saved page and a disposed plot carry none of it.
    const saved = await evaluate(`(async () => {
        let page = null; const trigger = AoV._triggerDownload;
        AoV._triggerDownload = text => { page = text; };
        try { await AoV.downloadPlotHtml('ri-points', 'saved'); } finally { AoV._triggerDownload = trigger; }
        const plot = new DOMParser().parseFromString(page, 'text/html').getElementById('ri-points');
        return [plot.hasAttribute('tabindex'), plot.style.touchAction];
    })()`);
    same(saved, [false, ''], 'the saved card\'s plot');
    await evaluate(`AoV.dispose('ri-points')`);
    same((await attrs('ri-points')).slice(2), [null, null], 'a disposed plot');
    check(errors.length === 0, 'console errors: ' + JSON.stringify(errors).slice(0, 500));
}, ['--hide-scrollbars']);

if (failures.length) { console.error(failures.join('\n')); console.log(failures.join('\n')); process.exitCode = 1; }
else console.log(`readout input checks passed (${checks})`);
