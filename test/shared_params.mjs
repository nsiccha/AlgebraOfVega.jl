import assert from 'node:assert/strict';
import {withPage} from './chrome.mjs';

await withPage(async ({command, evaluate, waitFor, errors}) => {
    await command('Runtime.enable');
    const resize = width => command('Emulation.setDeviceMetricsOverride',
        {width, height:1200, deviceScaleFactor:1, mobile:false});
    const ready = id => waitFor(`window.AoV && AoV.views.${id} && !AoV._renderJobs.${id}`);
    async function check(id, mode, day, level) {
        await ready(id);
        const state = await evaluate(`(() => {
            const view = AoV.views.${id}, ys = [];
            (function visit(node) {
                if (node.mark?.marktype === 'line' && Number.isFinite(node.y)) ys.push(node.datum.y);
                else node.items?.forEach(visit);
            })(view.scenegraph().root);
            return [view.signal('viewMode'), document.querySelector('#view select, #view input:checked').value,
                view.signal('dayIndex'), document.querySelector('input[type=range]').valueAsNumber,
                view.signal('level'), document.querySelector('select[name=level]').selectedIndex, ys];
        })()`);
        const offset = (mode === 'paths' ? 100 : 0) + 10 * day;
        assert.deepEqual(state, [mode, mode, day, day, level, level, [1,2,3].map(x => x + offset)]);
    }

    await resize(390);
    await check('A', 'fitted', 1, 1);
    await evaluate(`for (const [selector, value] of [['#view select','paths'], ['select[name=level]', '0'],
            ['input[type=range]', '5']]) {
        const el = document.querySelector(selector);
        el.value = value;
        el.dispatchEvent(new Event('input', {bubbles:true}));
        el.dispatchEvent(new Event('change', {bubbles:true}));
    }`);
    await waitFor('AoV.views.A.signal("dayIndex") === 5');
    await check('A', 'paths', 5, 0);
    const copy = await evaluate('document.querySelector("#next").href');
    const url = new URL(copy);
    assert.equal(url.hash, '#view');
    assert.deepEqual([...url.searchParams], [
        ['other', 'a&b'], ['aov.review.viewMode', '"paths"'], ['aov.review.level', '0']]);
    assert.deepEqual(await evaluate(`Array.from(document.querySelectorAll('body > a:not(#next)'),
        a => a.getAttribute('href'))`), ['elsewhere.html', 'https://example.org/B.html', 'B.html']);
    await evaluate('document.querySelector("#next").click()');
    await check('B', 'paths', 2, 0);
    assert.equal(await evaluate('location.href'), copy);
    assert.equal(await evaluate('AoV._cur.B.spec.params[0].value'), 'fitted');

    // The address is an initial value. A redraw must use the live choice.
    await evaluate('document.querySelector("#view input[value=fitted]").click()');
    await waitFor('AoV.views.B.signal("viewMode") === "fitted"');
    const gen = await evaluate('AoV._gens.B');
    await resize(980);
    await waitFor(`AoV._gens.B > ${gen} && !AoV._renderJobs.B`);
    await check('B', 'fitted', 2, 0);
    await evaluate('document.querySelector("#next").click()');
    await check('A', 'fitted', 1, 0);

    async function open(query, mode='fitted', level=1) {
        const target = new URL('B.html' + query, copy);
        await command('Page.navigate', {url:target.href});
        await check('B', mode, 2, level);
    }
    await open(url.search + url.hash, 'paths', 0);
    await open('');
    await open('?aov.other.viewMode="paths"&viewMode=paths&aov.review.dayIndex=3');
    await open('?aov.review.viewMode="missing"&aov.review.level="0"');
    await open('?aov.review.viewMode=malformed&aov.review.level=0', 'fitted', 0);
    await open('?aov.review.viewMode="paths"&aov.review.viewMode="fitted"');
    await evaluate('AoV.dispose("B")');
    assert.equal(await evaluate('document.querySelector("#next").getAttribute("href")'), './A.html?other=a%26b#view');
    assert.deepEqual(errors, []);
    console.log('linked reports passed');
});
