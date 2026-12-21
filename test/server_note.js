// A `signals=`-wired plot with and without a server (test/server_note.jl):
// a page that loads HTMX sends the brush to the server and shows no line; a
// page without HTMX, and the card "⬇ HTML" saves from either, shows one line
// under the plot and keeps the plot's own selection.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms || 10));
    const fixture = window.AOV_FIXTURE;
    const id = fixture.id;
    async function ready(win) {
        for (let i = 0; i < 500; i++) {
            const view = win.AoV && win.AoV.views && win.AoV.views[id];
            if (view && !win.AoV._inFlight[id]) return view;
            await pause();
        }
        throw new Error(id + ': embed did not complete');
    }
    // The points' opacities: the brush's condition fades the unselected.
    function opacities(view) {
        const out = {};
        (function walk(item) {
            if (item.mark && item.mark.marktype === 'symbol' && item.opacity !== undefined) {
                out[item.opacity] = (out[item.opacity] || 0) + 1;
            }
            (item.items || []).forEach(walk);
        })(view.scenegraph().root);
        return out;
    }
    const split = o => o[1] > 0 && o[0.15] > 0;
    // A drag over the left half of the plot, through the brush's pixel
    // signals: the selection store, the condition and `brush` all follow.
    const drag = view => view.signal('brush_x', [0, 150]).signal('brush_y', [0, 200]).runAsync();
    const notes = doc => [...doc.querySelectorAll('.aov-server-note')];
    const placed = (doc, note) => note.previousElementSibling === doc.getElementById(id);
    const errors = [];
    window.addEventListener('error', e => errors.push(String(e.message)));

    try {
        const view = await ready(window);
        await pause(50);
        const live = notes(document);
        check(live.length === (fixture.htmx ? 0 : 1), 'live page: ' + live.length + ' notes');
        check(fixture.htmx ? window.htmx.calls.length === 0 :
            live.length === 1 && live[0].textContent === fixture.note && placed(document, live[0]),
            'live page: note ' + JSON.stringify(live.map(n => n.textContent)));
        await drag(view);
        await pause(150);
        check(split(opacities(view)), 'live page: brush highlight ' + JSON.stringify(opacities(view)));
        if (fixture.htmx) {
            const calls = window.htmx.calls;
            check(calls.length === 1 && calls[0][0] === 'GET' && calls[0][1].indexOf('/stats?a=') === 0 &&
                calls[0][2] === '#stats', 'live page: requests ' + JSON.stringify(calls));
        } else {
            check(typeof window.htmx === 'undefined', 'live page: loads HTMX');
        }
        check(errors.length === 0, 'live page errors: ' + JSON.stringify(errors));

        let saved = null;
        const trigger = AoV._triggerDownload;
        AoV._triggerDownload = function (text) { saved = text; };
        try { await AoV.downloadPlotHtml(id, 'saved'); } finally { AoV._triggerDownload = trigger; }
        check(saved !== null, 'no HTML download');
        check(saved !== null && saved.indexOf('window.htmx=') === -1, 'saved page carries the HTMX stub');

        const frame = document.createElement('iframe');
        frame.style.width = '1000px';
        frame.style.height = '700px';
        const loaded = new Promise(resolve => frame.addEventListener('load', resolve, {once: true}));
        frame.srcdoc = saved || '';
        document.body.append(frame);
        await loaded;
        const win = frame.contentWindow;
        const savedErrors = [];
        win.addEventListener('error', e => savedErrors.push(String(e.message)));
        const savedView = await ready(win);
        check(win.AoV._plotData(id).length === AoV._plotData(id).length, 'saved page rows');
        await pause(50);
        const kept = notes(win.document);
        check(kept.length === 1, 'saved page: ' + kept.length + ' notes');
        check(kept.length === 1 && kept[0].textContent === fixture.note && placed(win.document, kept[0]),
            'saved page: note ' + JSON.stringify(kept.map(n => n.textContent)));
        await drag(savedView);
        await pause(150);
        check(split(opacities(savedView)), 'saved page: brush highlight ' + JSON.stringify(opacities(savedView)));
        check(savedErrors.length === 0, 'saved page errors: ' + JSON.stringify(savedErrors));
    } catch (error) {
        failures.push(error.stack || String(error));
    }
    const result = document.createElement('pre');
    result.id = 'aov-server-note-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.append(result);
})();
