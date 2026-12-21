import assert from 'node:assert/strict';
import {withPage} from './chrome.mjs';

await withPage(async ({command, evaluate, waitFor, errors}) => {
    const resize = width => command('Emulation.setDeviceMetricsOverride',
        {width, height:1600, deviceScaleFactor:1, mobile:false});
    async function key(key, windowsVirtualKeyCode) {
        for (const type of ['keyDown', 'keyUp'])
            await command('Input.dispatchKeyEvent', {type, key, code:key, windowsVirtualKeyCode});
    }
    await command('Runtime.enable');
    await resize(980);
    await waitFor('window.AoV && AoV.views.daily && !AoV._renderJobs.daily');
    await evaluate(`Object.assign(window, {
        plot: () => AoV.views.daily,
        slider: () => document.querySelector('#daily input[type=range]'),
        choice: () => document.querySelector('#mode input:checked'),
        lines: () => {
            const rows = [];
            (function visit(node) {
                if (node.mark?.marktype === 'line' && Number.isFinite(node.y)) rows.push(node.datum);
                else node.items?.forEach(visit);
            })(plot().scenegraph().root);
            return rows;
        }
    }) && true`);
    async function check(mode, day) {
        const {controls, rows} = await evaluate(`({
            controls: [plot().signal('displayMode'), plot().signal('dayIndex'),
                choice().value, slider().valueAsNumber, slider().nextElementSibling.textContent,
                document.querySelectorAll('#mode input').length,
                document.querySelectorAll('#daily input[type=range]').length],
            rows: lines()
        })`);
        assert.deepEqual(controls, [mode, day, mode, day, String(day), 3, 1]);
        assert.equal(rows.length, 15);
        assert.equal(new Set(rows.map(r => r.panel)).size, 5);
        assert.ok(rows.every(r => r.day === day && r.mode === mode));
    }
    async function redraw(trigger) {
        const gen = await evaluate('AoV._gens.daily');
        await trigger();
        await waitFor(`AoV._gens.daily > ${gen} && !AoV._renderJobs.daily`);
    }

    await check('fitted', 1);
    await evaluate(`document.querySelector('#mode input[value=paths]').click();
        slider().focus();
        slider().value = 45;
        slider().dispatchEvent(new Event('input', {bubbles:true}))`);
    await waitFor('lines()[0]?.day === 45');
    await check('paths', 45);
    await redraw(() => resize(1140));
    await check('paths', 45);
    assert.ok(await evaluate('document.activeElement === slider()'));
    await key('ArrowRight', 39);
    await waitFor('lines()[0]?.day === 46');
    await check('paths', 46);

    await key('End', 35);
    await waitFor('lines()[0]?.day === 83');
    await evaluate('choice().focus()');
    await redraw(() => command('Emulation.setEmulatedMedia',
        {features:[{name:'prefers-color-scheme', value:'dark'}]}));
    await check('paths', 83);
    assert.ok(await evaluate('document.activeElement === choice()'));
    await key('ArrowRight', 39);
    await waitFor('lines()[0]?.mode === "forward"');
    await check('forward', 83);

    // Reusing the id for a fresh embed reads the untouched authored defaults.
    await redraw(() => evaluate('AoV.embed("daily", AoV._cur.daily.spec).then(() => true)'));
    await check('fitted', 1);

    // A viewport redraw also keeps false. Unbound state is not a user input.
    await waitFor('AoV.views.other && !AoV._renderJobs.other');
    await evaluate(`AoV.views.other.signal('unbound', 2).run();
        document.querySelector('#other input[type=checkbox]').click()`);
    await waitFor('AoV.views.other.signal("enabled") === false');
    await evaluate('document.querySelector("section").hidden = true');
    await waitFor('!AoV.views.other');
    await evaluate('document.querySelector("section").hidden = false');
    await waitFor('AoV.views.other && !AoV._renderJobs.other');
    assert.deepEqual(await evaluate(`[AoV.views.other.signal('enabled'),
        document.querySelector('#other input[type=checkbox]').checked,
        AoV.views.other.signal('unbound')]`), [false, false, 1]);
    assert.deepEqual(errors, []);
    console.log('bound inputs passed');
});
