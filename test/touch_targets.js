// Where the primary pointer is coarse, every control AoV adds to a figure is
// at least 44 px high and Vega's tooltip text is 14 px (its title 16 px); with
// any other pointer they keep their compact size. `AOV_FIXTURE.coarse` says
// which pointer this page load has, and the driver checks that first.
(async function () {
    const failures = [];
    let checks = 0;
    const sizes = {};
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
    async function ready(id) {
        for (let i = 0; i < 500; i++) {
            if (AoV.views[id] && !AoV._inFlight[id]) return AoV.views[id];
            await pause(10);
        }
        throw new Error(id + ': embed did not complete');
    }
    const fixture = window.AOV_FIXTURE, coarse = fixture.coarse;
    const box = e => e.getBoundingClientRect();
    // A touch screen: 44 px at least. A mouse: the compact controls, all
    // under 40 px (the base sizes are 20 to 30 px).
    const sized = (e, what) => {
        const r = box(e);
        sizes[what] = Math.round(r.width) + 'x' + Math.round(r.height);
        if (coarse) check(r.height >= 44, what + ' is ' + r.height + ' px high on a touch screen');
        else check(r.height > 0 && r.height < 40, what + ' is ' + r.height + ' px high with a fine pointer');
    };
    try {
        for (const id of fixture.ids) await ready(id);
        // Positive control: the page load has the pointer the fixture says.
        check(matchMedia('(pointer: coarse)').matches === coarse,
            'the primary pointer is ' + (coarse ? 'not ' : '') + 'coarse, so this checks nothing');

        // Ribbons | Intervals and "Show intervals", after the uncaptioned plot.
        const ribbons = [...document.querySelectorAll('[data-aov-ribbon-view-for="tt-ribbon"]')];
        check(ribbons.length === 2 && ribbons.every(b => b.closest('div.aov-ribbon-view')), 'no Ribbons | Intervals pair after the plot');
        ribbons.forEach(b => sized(b, 'the ' + b.dataset.view + ' button'));
        const intervals = document.querySelector('[data-aov-intervals-for="tt-ribbon"]');
        check(!!(intervals && intervals.closest('div.aov-intervals')), 'no "Show intervals" switch after the plot');
        if (intervals) sized(intervals, 'the "Show intervals" switch');

        // The frame player: its ▶ is square on a touch screen, and the
        // slider's height is where a finger lands.
        const player = document.querySelector('[data-aov-frame-for="tt-frames"]');
        check(!!player, 'no frame player');
        const play = player.querySelector('.aov-frame-play'), slider = player.querySelector('.aov-frame-slider');
        sized(play, 'the frame player\'s play button');
        if (coarse) check(box(play).width >= 44, 'the play button is ' + box(play).width + ' px wide on a touch screen');
        sized(slider, 'the frame slider');
        // The slider still moves the frame.
        slider.value = '1';
        slider.dispatchEvent(new Event('input'));
        check(AoV._frames['tt-frames'].index === 1, 'the slider moved to frame ' + AoV._frames['tt-frames'].index);

        // The rows of the caption's download menu.
        const menu = document.getElementById('tt-menu-download-menu');
        check(!!menu, 'no download menu');
        menu.showPopover();
        await pause(50);
        const rows = [...menu.querySelectorAll('button')];
        check(rows.length >= 3, rows.length + ' download rows');
        rows.forEach((b, i) => sized(b, 'download row ' + i));
        menu.hidePopover();

        // The "Show data" bar under the captioned figure. On a touch screen it
        // is 44 px high with its label on the bar's middle. A mouse keeps the
        // page's disclosure look (HTMXObjects' bar is 43.2 px, so the compact
        // bound above does not apply): AoV's rule leaves it alone.
        const summary = document.getElementById('tt-menu').closest('figure').querySelector('details.aov-data-preview > summary');
        check(!!summary, 'no "Show data" bar under the captioned figure');
        if (summary) {
            const r = box(summary), c = getComputedStyle(summary);
            sizes['the "Show data" bar'] = Math.round(r.width) + 'x' + (Math.round(r.height * 100) / 100);
            if (coarse) {
                check(r.height >= 44, 'the "Show data" bar is ' + r.height + ' px high on a touch screen');
                const text = [...summary.childNodes].find(n => n.nodeType === Node.TEXT_NODE && n.textContent.trim());
                check(!!text, 'the "Show data" bar has no label');
                if (text) {
                    const range = document.createRange();
                    range.selectNodeContents(text);
                    const t = range.getBoundingClientRect(), off = (t.top + t.bottom) / 2 - (r.top + r.bottom) / 2;
                    check(Math.abs(off) <= 1, 'the "Show data" label sits ' + off + ' px off the bar\'s middle');
                }
            } else {
                check(r.height > 0 && (c.minHeight === 'auto' || c.minHeight === '0px') && c.display !== 'flex',
                    'with a fine pointer the "Show data" bar is ' + r.height + ' px high, min-height ' + c.minHeight + ', display ' + c.display);
            }
        }

        // A map's reset button, shown as a zoom shows it.
        const reset = document.querySelector('#tt-map .aov-zoom-reset');
        check(!!reset, 'the map has no reset button');
        if (reset) {
            reset.hidden = false;
            sized(reset, 'the map\'s reset button');
            reset.hidden = true;
        }

        // A data table's pager (more than 1,000 rows).
        const host = document.createElement('div');
        document.body.append(host);
        host.append(AoV._buildSortableTable(Array.from({length: 1200}, (_, i) => ({i: i})), null, host));
        const pages = [...host.querySelectorAll('.aov-table-pager > button')];
        check(pages.length > 2, pages.length + ' pager buttons');
        pages.slice(0, 3).forEach((b, i) => sized(b, 'pager button ' + i));
        host.remove();

        // Vega's tooltip, as a tap or a hover opens it.
        const view = AoV.views['tt-menu'];
        view.tooltip()(view._handler, {clientX: 60, clientY: 60}, null, {title: 'Run 3', rate: 0.5});
        const tip = document.getElementById('vg-tooltip-element');
        check(!!(tip && tip.classList.contains('visible')), 'no tooltip shown');
        if (tip) {
            const font = getComputedStyle(tip).fontSize, title = tip.querySelector('h2'), cell = tip.querySelector('td');
            sizes.tooltip = font;
            check(font === (coarse ? '14px' : '11px'), 'the tooltip text is ' + font);
            check(!!title && getComputedStyle(title).fontSize === (coarse ? '16px' : '13px'),
                'the tooltip title is ' + (title && getComputedStyle(title).fontSize));
            check(!!cell && getComputedStyle(cell).fontSize === font, 'a tooltip cell is ' + (cell && getComputedStyle(cell).fontSize));
        }
    } catch (error) {
        failures.push(error.stack || String(error));
    }
    const result = document.createElement('pre');
    result.id = 'aov-touch-targets-results';
    result.textContent = JSON.stringify({checks, failures, sizes});
    document.body.append(result);
    document.title = failures.length ? 'FAIL' : 'PASS';
})();
