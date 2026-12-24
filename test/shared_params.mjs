import assert from 'node:assert/strict';
import {withPage} from './chrome.mjs';

await withPage(async ({command, evaluate, waitFor, key, errors}) => {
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
                view.signal('dayIndex'), document.querySelector('#day input').valueAsNumber,
                document.querySelector('#day input + span').textContent,
                view.signal('level'), document.querySelector('select[name=level]').selectedIndex, ys];
        })()`);
        const offset = 100 * ['fitted','paths','forward'].indexOf(mode) + 10 * day;
        assert.deepEqual(state, [mode, mode, day, day, String(day), level, level, [1,2,3].map(x => x + offset)]);
    }

    // Links to a place in the open page move within it: the page is not
    // loaded again and keeps every input, the unshared ones included.
    const places = () => evaluate(`Array.from(document.querySelectorAll('nav a'), a => a.getAttribute('href'))`);
    async function followPlaces(id, mode, day, level) {
        const search = await evaluate('location.search');
        await evaluate('window.samePage = true');
        for (const [i, hash] of [[0, '#view'], [1, ''], [2, '#view']]) {
            await evaluate(`document.querySelectorAll('nav a')[${i}].click()`);
            await waitFor(`location.hash === "${hash}"`);
            await check(id, mode, day, level);
            assert.deepEqual(await evaluate('[window.samePage, location.search, location.hash]'), [true, search, hash]);
        }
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
    assert.deepEqual(await places(), ['#view', '#', 'A.html#view',
        'A.html?aov.review.viewMode=%22paths%22&aov.review.level=0']);
    await followPlaces('A', 'paths', 5, 0);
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
    // Values in the address stay on a link to a place in the page, also
    // after the reader has chosen others. A link that loads the page takes those.
    await evaluate('document.querySelector("#view input[value=forward]").click()');
    await waitFor('AoV.views.B.signal("viewMode") === "forward"');
    assert.deepEqual(await places(), ['#view', '#', 'B.html?aov.review.viewMode=%22forward%22&aov.review.level=0#view',
        'B.html?aov.review.viewMode=%22forward%22&aov.review.level=0']);
    await open('?aov.review.viewMode="paths"&aov.review.level=0', 'paths', 0);
    await evaluate('document.querySelector("#view input[value=forward]").click()');
    await waitFor('AoV.views.B.signal("viewMode") === "forward"');
    const address = await evaluate('location.search');
    assert.deepEqual(await places(), ['#view', '#', `B.html${address}#view`,
        'B.html?aov.review.viewMode=%22forward%22&aov.review.level=0']);
    await followPlaces('B', 'forward', 2, 0);
    await open('');
    await open('?aov.other.viewMode="paths"&viewMode=paths&aov.review.dayIndex=3');
    await open('?aov.review.viewMode="missing"&aov.review.level="0"');
    await open('?aov.review.viewMode=malformed&aov.review.level=0', 'fitted', 0);
    await open('?aov.review.viewMode="paths"&aov.review.viewMode="fitted"');
    await evaluate('AoV.dispose("B")');
    assert.equal(await evaluate('document.querySelector("#next").getAttribute("href")'), './A.html?other=a%26b#view');

    // A history traversal rebuilds the document. Chrome restores form
    // values without input events, even when the page shares nothing.
    async function traverse(direction, id, mode) {
        await evaluate(`history.${direction}()`);
        await ready(id);
        await waitFor(`document.readyState === "complete" && AoV.views.${id}.signal("viewMode") === "${mode}"`);
        assert.equal(await evaluate('performance.getEntriesByType("navigation")[0].type'), 'back_forward');
    }
    const focus = selector => evaluate(`document.querySelector("${selector}").focus()`);
    const link = () => evaluate('document.querySelector("#next").getAttribute("href")');
    for (const [id, query] of [['A','?aov.review.viewMode=%22paths%22'], ['A',''], ['C','']]) {
        const shared = id === 'A', address = new URL(id + '.html' + query, copy).href;
        await command('Page.navigate', {url:address});
        await check(id, query ? 'paths' : 'fitted', 1, 1);
        await focus('#day input');
        await key('ArrowRight', 39);
        await focus('#view select');
        await key('End', 35);
        await focus('select[name=level]');
        await key('Home', 36);
        await check(id, 'forward', 2, 0);
        const outgoing = await link();
        await evaluate('document.querySelector("#next").click()');
        await check('B', shared ? 'forward' : 'fitted', 2, shared ? 0 : 1);
        await evaluate('document.querySelector("#view input[value=paths]").click()');
        await check('B', 'paths', 2, shared ? 0 : 1);
        await traverse('back', id, 'forward');
        await check(id, 'forward', 2, 0);
        assert.equal(await evaluate('location.href'), address);
        assert.equal(await link(), outgoing);
        await focus('#day input');
        await key('ArrowRight', 39);
        await focus('#view select');
        await key('Home', 36);
        await check(id, 'fitted', 3, 0);
        assert.equal(await link(), shared
            ? './B.html?other=a%26b&aov.review.viewMode=%22fitted%22&aov.review.level=0#view'
            : './B.html?other=a%26b#view');
        await traverse('forward', 'B', 'paths');
        await check('B', 'paths', 2, shared ? 0 : 1);
    }
    assert.deepEqual(errors, []);
    console.log('linked reports passed');
}, ['--disable-features=BackForwardCache']);
