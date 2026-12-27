// Step charts that hold their value, keyboard stops and notes in the readout
// (see step_readout.jl), with the pointer and keys Chrome itself makes.
import {withPage} from './chrome.mjs';
import {pause, readoutPage} from './readout_page.mjs';

const failures = [];
let checks = 0;
const check = (ok, message) => { checks++; if (!ok) failures.push(message); };

await withPage(async page => {
    const {command, evaluate, waitFor, errors} = page;
    const ids = ['st-keyed', 'st-plain', 'st-ended', 'st-gap', 'st-timed', 'st-mixed', 'st-band', 'st-times', 'st-dates', 'st-ecdf', 'st-facets', 'st-stack'];
    const {load, plot, seen, press, focus, mouse} = readoutPage(page, ids);
    await command('Emulation.setDeviceMetricsOverride', {width: 1000, height: 900, deviceScaleFactor: 1, mobile: false});
    await load();
    const is = (got, want, what) => check(got === want, `${what} shows "${got}", not "${want}"`);
    // The pointer at x value `v` of a plot (of its panel `k`), `off` px beside it.
    async function point(id, v, {k = 0, off = 0} = {}) {
        const p = await plot(id);
        const x = await evaluate(`(() => {
            const v = AoV.views['${id}'], s = AoV._readoutScopes(v, AoV._readouts['${id}'].plan)[${k}];
            return AoV._readoutFrame(v).left + s.x + AoV._readoutScale(v, s)(${v});
        })()`);
        await mouse('mouseMoved', x + off, p.y + 6);
        await pause(40);
        return seen();
    }
    const away = async () => { await mouse('mouseMoved', 5, 5); await pause(40); };
    const rule = id => evaluate(`(() => {
        const v = AoV.views['${id}'], rule = document.querySelector('#${id} .aov-readout-rule');
        const r = rule && rule.getBoundingClientRect();
        return r && Number(v.scale('x').invert(r.left + 0.5 - AoV._readoutFrame(v).left).toPrecision(2));
    })()`);

    // --- The pointer, on a log axis ---
    for (const [v, want] of [
        [1, 'Seconds: 1 Result: 0 · 0/2 Start: 0 · 0/2'],
        [2.667, 'Seconds: 2.667 Result: 0 · 0/2 Start: 50 · 1/2'],      // a jump reads after it
        [5, 'Seconds: 5 Result: 0 · 0/2 Start: 50 · 1/2'],              // between the rows
        [8, 'Seconds: 8 Result: 50 · 1/2 Start: 50 · 1/2'],
        [16, 'Seconds: 16 Result: 50 · 1/2, 1 running Start: 100 · 2/2'],
        [30, 'Seconds: 30 Result: 100 · 2/2 Start: 100 · 2/2'],
        [80, 'Seconds: 80 Result: 100 · 2/2 Start: 100 · 2/2']]) {      // past every row
        is(await point('st-keyed', v), want, `the pointer at ${v} s`);
    }
    is(await point('st-keyed', 8, {off: -2}), 'Seconds: 8 Result: 50 · 1/2 Start: 50 · 1/2', 'two pixels before the jump');
    is((await point('st-keyed', 8, {off: -8})).replace(/^Seconds: [\d.]+ /, ''), 'Result: 0 · 0/2 Start: 50 · 1/2', 'eight pixels before the jump');
    // The same chart without options reads as before.
    is(await point('st-plain', 5), 'Seconds: 8 Result: 50', 'without options, the pointer at 5 s');
    is(await point('st-plain', 2.667), 'Seconds: 2.667 Start: 50', 'without options, the pointer at 2.667 s');
    // A row without a value ends a held line, and is no zero.
    is(await point('st-ended', 40), 'Seconds: 40 Result: 100 Start: 100', 'before the missing value');
    is(await point('st-ended', 50), 'Seconds: 50 Start: 100', 'at the missing value');
    is(await point('st-ended', 80), 'Seconds: 80 Start: 100', 'after the missing value');
    is(await point('st-gap', 50), 'Seconds: 30 Result: 100', 'without options, at the missing value');
    // Beside a line that has values at its rows only, the nearest row is read.
    is(await point('st-mixed', 3.6), 'Seconds: 2.667 Result: 0 Start: 50', 'a mixed panel at 3.6 s');
    is(await point('st-mixed', 19), 'Seconds: 20 Result: 50 Start: 100 Fit: 90', 'a mixed panel at 19 s');
    is(await point('st-band', 4), 'Seconds: 4 Share (%): 20 (10–40) · 1,234', 'a held band');
    is(await point('st-band', 10), 'Seconds: 10 Share (%): 60 (50–70) · 56', 'a held band at its last row');
    is(await point('st-facets', 6, {k: 0}), 'Seconds: 6 Value: 2', 'the first panel on its own x');
    is(await point('st-facets', 600, {k: 1}), 'Seconds: 600 Value: 5', 'the second panel on its own x');
    is(await point('st-stack', 5), 'Seconds: 5 Share (%) Result: 0 · 0/2 Start: 50 · 1/2 Queue: 7', 'a stack at 5 s');
    await away();
    is(await seen(), '', 'the pointer outside');

    is(await point('st-ecdf', 3), 'Value: 3 Cumulative Proportion: 0.5 · x', 'an empirical distribution');
    await away();

    // --- The keyboard ---
    async function walk(id, steps) {
        for (const [name, want] of steps) is(await press(name), want, `${name} on ${id}`);
    }
    const at = {5: 'Seconds: 5 Result: 0 · 0/2 Start: 50 · 1/2', 8: 'Seconds: 8 Result: 50 · 1/2 Start: 50 · 1/2',
        20: 'Seconds: 20 Result: 50 · 1/2, 1 running Start: 100 · 2/2', 60: 'Seconds: 60 Result: 100 · 2/2 Start: 100 · 2/2'};
    let p = await focus('st-keyed');
    is(await seen(), at[8], 'focus');
    // 500 s lies outside the axis.
    await walk('st-keyed', [['ArrowRight', at[20]], ['ArrowUp', at[60]], ['ArrowRight', at[60]], ['ArrowDown', at[20]], ['ArrowLeft', at[8]],
        ['Home', at[5]], ['ArrowLeft', at[5]], ['End', at[60]], ['Escape', ''], ['ArrowRight', at[8]]]);
    check(await evaluate('scrollY') === p.page, 'the keys scroll the page');
    // On from where the pointer reads, a stop or not.
    await point('st-keyed', 14);
    is(await press('ArrowRight'), at[20], '→ from the pointer at 14 s');
    await point('st-keyed', 14);
    is(await press('ArrowLeft'), at[8], '← from the pointer at 14 s');
    await away();
    await evaluate('document.activeElement.blur()');
    is(await seen(), '', 'leaving the plot');

    // --- A resize, and Escape ---
    async function resize(width) {
        await evaluate(`window.before = AoV.views['st-keyed']; document.body.style.width = '${width}px'`);
        await waitFor(`AoV.views['st-keyed'] !== before && !AoV._inFlight['st-keyed'] && ${JSON.stringify(ids)}.every(id => !AoV._inFlight[id])`);
        await pause(150);
    }
    await focus('st-keyed');
    await press('ArrowRight');
    const wide = await evaluate(`AoV.views['st-keyed'].width()`);
    await resize(420);
    const narrow = await evaluate(`AoV.views['st-keyed'].width()`);
    check(narrow < wide - 100, `the plot goes from ${wide} to ${narrow} px`);
    is(await seen(), at[20], 'the resized plot');
    check(await rule('st-keyed') === 20, 'after the resize the rule stands at ' + await rule('st-keyed'));
    is(await press('ArrowRight'), at[60], '→ after the resize');
    is(await press('Escape'), '', 'Escape after the resize');
    await resize(700);
    is(await seen(), '', 'a resize after Escape');
    check(await evaluate(`document.activeElement === el('st-keyed')`), 'the resize takes the focus');
    is(await press('ArrowLeft'), at[8], '← after Escape and a resize');
    await evaluate('document.activeElement.blur()');

    // A click reads where it points and leaves the opening x to the keyboard.
    p = await plot('st-keyed');
    const click = {button: 'left', buttons: 1, clickCount: 1};
    await point('st-keyed', 60);
    const x = await evaluate(`AoV._readoutFrame(AoV.views['st-keyed']).left + AoV.views['st-keyed'].scale('x')(60)`);
    await mouse('mousePressed', x, p.y + 6, click);
    await mouse('mouseReleased', x, p.y + 6, {button: 'left', clickCount: 1});
    await pause(80);
    is(await seen(), at[60], 'a click at 60 s');
    await away();
    await evaluate('document.activeElement.blur()');

    // Without options nothing opens by itself and ↑ is the page's.
    await focus('st-plain');
    is(await seen(), '', 'without options, focus');
    await walk('st-plain', [['ArrowUp', ''], ['ArrowRight', 'Seconds: 1 Result: 0 Start: 0'], ['ArrowRight', 'Seconds: 2.667 Start: 50']]);
    // Without stops the keys visit the rows of every series.
    await focus('st-ended');
    await walk('st-ended', [['ArrowRight', 'Seconds: 1 Result: 0 Start: 0'], ['ArrowRight', 'Seconds: 2.667 Result: 0 Start: 50'],
        ['ArrowRight', 'Seconds: 8 Result: 50 Start: 50'], ['End', 'Seconds: 50 Start: 100']]);
    // A stop in a mixed panel is read at the nearest row.
    await focus('st-mixed');
    await walk('st-mixed', [['ArrowRight', 'Seconds: 2.667 Result: 0 Start: 50'], ['ArrowRight', 'Seconds: 20 Result: 50 Start: 100 Fit: 90']]);
    // Each panel stops at the values its own x scale shows.
    await focus('st-facets');
    await walk('st-facets', [['ArrowRight', 'Seconds: 2 Value: 1'], ['ArrowRight', 'Seconds: 5 Value: 2'],
        ['ArrowRight', 'Seconds: 200 Value: 4'], ['ArrowRight', 'Seconds: 500 Value: 5'], ['ArrowLeft', 'Seconds: 200 Value: 4'], ['ArrowLeft', 'Seconds: 5 Value: 2']]);
    await focus('st-stack');
    is(await seen(), 'Seconds: 20 Share (%) Result: 50 · 1/2, 1 running Start: 100 · 2/2 Queue: 8', 'focus on a stack');
    // Times between the rows. The link group hears of the rows only.
    await focus('st-timed');
    is(await seen(), '2026-03-01 15:00 Level: 3', 'focus on times');
    check(JSON.stringify(await evaluate('told')) === '[]', 'a time between rows tells the group ' + JSON.stringify(await evaluate('told')));
    await walk('st-timed', [['ArrowRight', '2026-03-01 18:00 Level: 2'], ['ArrowLeft', '2026-03-01 15:00 Level: 3']]);
    const told = JSON.stringify(await evaluate('told'));
    check(told === '["2026-03-01T18:00:00",null]', 'the times tell the group ' + told);
    // A date among times is that day's midnight where the reader is, and a
    // time among dates is on that date, in every time zone.
    for (const timezoneId of ['America/New_York', 'Asia/Kolkata', 'Europe/Berlin']) {
        await command('Emulation.setTimezoneOverride', {timezoneId});
        await command('Page.reload');
        await pause(300);
        await load();
        await focus('st-times');
        is(await seen(), '2026-03-01 00:00 Level: 1', `focus on times in ${timezoneId}`);
        await walk('st-times', [['ArrowRight', '2026-03-02 00:00 Level: 3']]);
        await focus('st-dates');
        is(await seen(), '2026-03-03 Level: 3', `focus on dates in ${timezoneId}`);
        await walk('st-dates', [['ArrowLeft', '2026-03-02 Level: 1']]);
    }
    check(errors.length === 0, 'console errors: ' + JSON.stringify(errors).slice(0, 500));
}, ['--hide-scrollbars']);

if (failures.length) { console.error(failures.join('\n')); console.log(failures.join('\n')); process.exitCode = 1; }
else console.log(`step readout checks passed (${checks})`);
