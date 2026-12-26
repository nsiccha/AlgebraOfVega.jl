// Tooltips of plots inside an open dialog, a popover or neither: shown on top,
// at the same place and size, and leaving nothing behind.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
    const el = id => document.getElementById(id);
    const tip = () => el('vg-tooltip-element');
    // Each time an element enters the top layer, in order: the last one is on top.
    const entered = [];
    for (const [proto, name] of [[HTMLDialogElement.prototype, 'showModal'], [HTMLElement.prototype, 'showPopover']]) {
        const show = proto[name];
        proto[name] = function () { entered.push(this.id); return show.apply(this, arguments); };
    }
    const mark = view => {
        let found = null;
        (function walk(item) {
            if (item.mark && item.mark.role === 'mark' && item.tooltip != null) found = found || item;
            (item.items || []).forEach(walk);
        })(view.scenegraph().root);
        return found;
    };
    // Vega's own tooltip path, as a hover and the runtime's tap both reach it.
    const hover = async (id, x, y) => {
        const view = AoV.views[id];
        view._handler.handleTooltip({clientX: x, clientY: y}, mark(view), true);
        await sleep(0);
        const r = tip().getBoundingClientRect();
        return {shown: getComputedStyle(tip()).visibility === 'visible' && r.width > 0, raised: tip().matches(':popover-open'),
            box: [r.left, r.top, r.width, r.height].map(Math.round).join(' ')};
    };
    const leave = async id => {
        const view = AoV.views[id];
        view._handler.handleTooltip({clientX: 0, clientY: 0}, mark(view), false);
        await sleep(0);
    };
    // Chrome sends `close` with the next frame.
    const closed = async id => {
        const sent = new Promise(resolve => el(id).addEventListener('close', resolve, {once: true}));
        el(id).close();
        await sent;
        await sleep(0);
    };
    const gone = what => check(!tip().hasAttribute('popover') && getComputedStyle(tip()).visibility === 'hidden' &&
        !/-theme/.test(tip().className), what + ': left behind ' + tip().outerHTML.slice(0, 120));
    try {
        for (const id of ['dt-page', 'dt-one', 'dt-two', 'dt-pop']) {
            while (!AoV.views[id] || AoV._inFlight[id]) await sleep(10);
        }
        // Nothing open: the tooltip stays an ordinary element of the page.
        const spots = [[100, 100], [innerWidth - 5, innerHeight - 5]], plain = [];
        for (const [x, y] of spots) {
            const h = await hover('dt-page', x, y);
            check(h.shown && !h.raised && !tip().hasAttribute('popover'), 'page: ' + JSON.stringify(h));
            plain.push(h.box);
        }
        await leave('dt-page');
        gone('page');

        // In a dialog: over it, where it would be on the page, on the first
        // move and on later ones.
        el('one').showModal();
        for (const round of [1, 2]) for (const [k, [x, y]] of spots.entries()) {
            const h = await hover('dt-one', x, y);
            check(h.shown && h.raised && entered[entered.length - 1] === 'vg-tooltip-element', 'dialog: ' + JSON.stringify(h) + entered);
            check(h.box === plain[k], 'dialog, move ' + round + ': at ' + h.box + ', on the page ' + plain[k]);
        }
        check(entered.filter(id => id === 'vg-tooltip-element').length === 1, 'moves raised the tooltip again: ' + entered);
        await leave('dt-one');
        gone('dialog');

        // A second dialog over the first, opened while the tooltip shows.
        await hover('dt-one', 100, 100);
        el('two').showModal();
        const over = await hover('dt-two', 100, 100);
        check(over.raised && entered[entered.length - 1] === 'vg-tooltip-element', 'second dialog: ' + JSON.stringify(over) + entered);
        // Closed with the tooltip showing, a dialog takes it along.
        await closed('two');
        gone('second dialog closed');
        check((await hover('dt-one', 100, 100)).raised, 'first dialog, after the second');
        await closed('one');
        gone('first dialog closed');

        // A plot in a popover, which is drawn above the page as well.
        el('pop').showPopover();
        check((await hover('dt-pop', 100, 100)).raised && el('pop').matches(':popover-open'), 'popover');
        await leave('dt-pop');
        gone('popover');
        el('pop').hidePopover();

        const again = await hover('dt-page', 100, 100);
        check(again.shown && !again.raised && again.box === plain[0], 'page again: ' + JSON.stringify(again));
        await leave('dt-page');

        // Force a tooltip that fits the window but neither side of the
        // pointer, independent of the test machine's fonts. Move it again
        // while visible, close to the top edge.
        tip().style.minWidth = '55vw';
        for (const id of ['dt-page', 'dt-one']) {
            if (id === 'dt-one') el('one').showModal();
            for (const y of [innerHeight / 2, 5]) {
                const h = await hover(id, innerWidth / 2, y);
                const r = tip().getBoundingClientRect();
                check(h.shown && h.raised === (id === 'dt-one') && r.width > innerWidth / 2 &&
                    r.left >= 0 && r.right <= innerWidth && r.top >= 0 && r.bottom <= innerHeight,
                    id + ' wide tooltip at y=' + y + ': ' + JSON.stringify(h));
            }
            if (id === 'dt-one') await closed('one');
            else await leave(id);
            gone(id + ' wide tooltip');
        }
        tip().style.minWidth = '';

        // A page that makes the element a popover itself keeps it as it is.
        tip().setAttribute('popover', 'manual');
        el('one').showModal();
        tip().showPopover();
        await hover('dt-one', 100, 100);
        await leave('dt-one');
        check(tip().getAttribute('popover') === 'manual', "the page's own popover was taken away");
    } catch (error) { failures.push(String(error && error.stack || error)); }
    const out = document.createElement('pre');
    out.id = 'aov-dialog-tooltip-results';
    out.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(out);
})();
