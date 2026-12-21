// A captioned plot's bottom padding in the browser, on a Pico page: each
// captioned plot against the same plot uncaptioned (Vega's 5 px).
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
    async function ready(id) {
        for (let i = 0; i < 800; i++) {
            if (AoV.views && AoV.views[id] && !AoV._inFlight[id]) return;
            await sleep(10);
        }
        throw new Error(id + ': embed did not complete');
    }
    const canvasOf = id => document.querySelector('#' + id + ' canvas.marks');
    const checkInk = id => {
        const c = canvasOf(id), b = canvasOf(id + '-bare');
        check(c.width === b.width, id + ': same width: ' + c.width + ' vs ' + b.width);
        // Reading to the reference height returns transparent pixels beyond
        // the shorter canvas. A single missing antialiased pixel must fail.
        const pixels = canvas => canvas.getContext('2d').getImageData(0, 0, b.width, b.height).data;
        const px = pixels(c), ref = pixels(b);
        check(px.every((v, i) => v === ref[i]), id + ': ink differs from the 5 px reference');
        let last = -1, painted = 0;
        for (let y = 0; y < c.height; y++) {
            for (let x = 0; x < c.width; x++) {
                if (px[4 * (y * c.width + x) + 3]) { last = y; painted++; break; }
            }
        }
        check(painted > 20, id + ': the plot is painted: ' + painted + ' rows');
        const blank = c.height - 1 - last;
        // The font can need more space than the letters in this title.
        check(blank >= 1 && blank <= 3, id + ': blank rows below: ' + blank);
    };
    // A system font is installed when text in it is not as wide as in the fallback.
    const installed = family => {
        const ctx = document.createElement('canvas').getContext('2d'), probe = 'mmmmmmmmmmlli WQ';
        return ['monospace', 'serif'].some(base => {
            ctx.font = '40px ' + base;
            const w = ctx.measureText(probe).width;
            ctx.font = '40px "' + family + '", ' + base;
            return ctx.measureText(probe).width !== w;
        });
    };
    const sides = (p, n) => p.top === n && p.left === n && p.right === n;
    const pads = {};
    const intervals = ['cp-day', 'cp-if'];
    const pairs = ['cp-page', 'cp-serif', 'cp-lm', 'cp-lato', 'cp-big', ...intervals];

    try {
        for (const id of pairs) { await ready(id); await ready(id + '-bare'); }
        await ready('cp-own'); await ready('cp-data');

        for (const id of pairs) {
            const p = AoV.views[id].padding(), bare = AoV.views[id + '-bare'].padding();
            pads[id] = p.bottom;
            check(sides(bare, 5) && bare.bottom === 5, id + '-bare: an uncaptioned plot keeps 5 px: ' + JSON.stringify(bare));
            check(sides(p, 5), id + ': the top and the sides stay 5 px: ' + JSON.stringify(p));
            check(p.bottom >= 1 && p.bottom < 5, id + ': bottom padding ' + p.bottom);
            const c = canvasOf(id), b = canvasOf(id + '-bare');
            check(b.height - c.height === 5 - p.bottom, id + ': only the padding goes: ' + c.height + ' vs ' + b.height);
            checkInk(id);
        }
        check(canvasOf('cp-day').height === canvasOf('cp-if').height, 'interval height depends on title wording');
        // The room follows the font: Lato's letters fit Vega's text box,
        // DejaVu Serif's and Latin Modern's reach further below it.
        if (installed('Lato') && installed('DejaVu Serif'))
            check(pads['cp-lato'] < pads['cp-serif'], 'the padding follows the font: ' + JSON.stringify(pads));
        if (installed('Lato') && installed('Latin Modern Roman'))
            check(pads['cp-lato'] < pads['cp-lm'], 'the padding follows the font: ' + JSON.stringify(pads));

        // An authored padding stays as written.
        const own = AoV.views['cp-own'].padding();
        check(sides(own, 12) && own.bottom === 12, 'cp-own: config(padding=12) stays: ' + JSON.stringify(own));
        // A figure with its data preview below the plot is captioned too.
        const withData = AoV.views['cp-data'].padding();
        check(sides(withData, 5) && withData.bottom === pads['cp-page'], 'cp-data: ' + JSON.stringify(withData));
        check(document.querySelector('#cp-data').closest('figure').querySelector('details.aov-data-preview') !== null,
            'cp-data: the data preview is there');

        // A theme change re-embeds the plot; it keeps its padding, and the
        // image a dark page downloads is a second drawing of the shown size.
        const before = AoV.views['cp-page'];
        document.documentElement.setAttribute('data-theme', 'dark');
        document.getAnimations().forEach(a => a.finish());
        AoV.refreshTheme();
        for (let i = 0; i < 100 && AoV.views['cp-page'] === before; i++) await sleep(20);
        await ready('cp-page');
        check(AoV.views['cp-page'] !== before, 'the theme change re-embedded the plot');
        check(AoV._darkPage(AoV._els['cp-page']), 'the page is dark');
        const dark = AoV.views['cp-page'].padding();
        check(sides(dark, 5) && dark.bottom === pads['cp-page'], 'the re-embed keeps the padding: ' + JSON.stringify(dark));
        for (const id of intervals) {
            await ready(id);
            await ready(id + '-bare');
            check(AoV.views[id].padding().bottom === pads[id], id + ': dark theme changed the padding');
            checkInk(id);
        }
        const url = await AoV.plotImageURL('cp-page', 'png', {scale: 1});
        const img = new Image();
        await new Promise((resolve, reject) => { img.onload = resolve; img.onerror = reject; img.src = url; });
        const shown = canvasOf('cp-page');
        check(img.height === shown.height && img.width === shown.width,
            'the dark page image has the shown size: ' + img.width + 'x' + img.height + ' vs ' + shown.width + 'x' + shown.height);
    } catch (err) {
        failures.push('driver error: ' + (err && err.stack || err));
    }
    const pre = document.createElement('pre');
    pre.id = 'aov-caption-padding-results';
    pre.textContent = JSON.stringify({checks, failures, pads});
    document.body.appendChild(pre);
})();
