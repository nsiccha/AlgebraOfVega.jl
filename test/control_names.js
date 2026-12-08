// Every control of a captioned figure is named after the figure, those Julia
// draws and those the runtime adds alike, so no two figures' controls share a
// name (snag aov-figure-chrom-1490d03d). A plot without a caption keeps its
// controls' words.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
    async function ready(id) {
        for (let i = 0; i < 500; i++) {
            if (AoV.views[id] && !AoV._inFlight[id]) return AoV.views[id];
            await pause(10);
        }
        throw new Error(id + ': embed did not complete');
    }
    const name = e => e.getAttribute('aria-label');
    const figureOf = id => document.getElementById(id).closest('figure');
    // What a reader can reach in a figure: its buttons, disclosures and sliders.
    const controls = fig => [...fig.querySelectorAll('button, summary, input[type="range"]')];
    try {
        for (const id of ['cn-ribbon', 'cn-two', 'cn-map', 'cn-frames', 'cn-plain', 'cn-bare']) await ready(id);
        await pause(200);

        // The runtime's copy of the naming rule agrees with Julia's.
        for (const c of window.AOV_FIXTURE.cases) {
            const got = AoV._controlLabel(c.word, c.name);
            check(got === c.expected, 'rule: ' + JSON.stringify([c.word, c.name]) + ' gives ' +
                JSON.stringify(got) + ', Julia ' + JSON.stringify(c.expected));
        }

        // Every control of every captioned figure: its words, then the figure's title.
        const titles = {'cn-ribbon': 'Fälle je Woche', 'cn-two': 'Two layers', 'cn-map': 'Regions',
                        'cn-frames': 'Over time', 'cn-plain': 'Plain'};
        const all = [];
        for (const [id, title] of Object.entries(titles)) {
            const fig = figureOf(id);
            check(fig.getAttribute('data-aov-name') === title, id + ': figure name ' + fig.getAttribute('data-aov-name'));
            const found = controls(fig);
            check(found.length >= 2, id + ': ' + found.length + ' controls');
            for (const c of found) {
                const n = name(c);
                check(!!n && n.endsWith(': ' + title), id + ': ' + c.tagName + ' "' + c.textContent.trim() + '" is named ' + JSON.stringify(n));
                check(!n || !/^[⬇▾▶⏸]/.test(n), id + ': a symbol starts the name ' + JSON.stringify(n));
                all.push(n);
            }
        }
        check(new Set(all).size === all.length, 'two controls share a name: ' + JSON.stringify(all));

        // The runtime's controls, each by its own words.
        const ribbon = figureOf('cn-ribbon');
        const views = [...ribbon.querySelectorAll('[data-aov-ribbon-view-for="cn-ribbon"]')];
        check(views.length === 2, views.length + ' Ribbons | Intervals buttons');
        check(views.map(name).join() === views.map(b => b.textContent + ': Fälle je Woche').join(),
            'Ribbons | Intervals: ' + views.map(name).join());
        const shown = ribbon.querySelector('[data-aov-intervals-for="cn-ribbon"]');
        check(!!shown && name(shown) === 'Intervalle zeigen: Fälle je Woche', 'Show intervals: ' + (shown && name(shown)));
        // A click keeps it named (the switch writes its words again).
        if (shown) {
            shown.click();
            await pause(100);
            check(shown.getAttribute('aria-pressed') === 'false' && name(shown) === 'Intervalle zeigen: Fälle je Woche',
                'after a click: ' + shown.getAttribute('aria-pressed') + ' ' + name(shown));
            shown.click();
            await pause(100);
        }

        // One CSV entry per dataset, each with its dataset and the figure.
        const two = document.getElementById('cn-two-download-menu');
        const csv = [...two.querySelectorAll('button[data-aov-csv]')];
        check(csv.map(name).join() === 'CSV · _s1: Two layers,CSV · _s2: Two layers', 'CSV entries: ' + csv.map(name).join());
        check(csv.map(b => b.textContent).join() === '⬇ CSV · _s1,⬇ CSV · _s2', 'CSV words: ' + csv.map(b => b.textContent).join());
        const toggle = document.querySelector('[popovertarget="cn-two-download-menu"]:not([popovertargetaction])');
        check(name(toggle) === 'Export: Two layers', 'Export: ' + name(toggle));
        const plain = [...figureOf('cn-plain').querySelectorAll('.caption-actions > button')].map(name);
        check(plain.join() === 'CSV · _s1: Plain,CSV · _s2: Plain,PNG: Plain,SVG: Plain,HTML: Plain', 'separate buttons: ' + plain.join());

        // The map's Reset zoom, there while hidden.
        const reset = figureOf('cn-map').querySelector('.aov-zoom-reset');
        check(!!reset && name(reset) === 'Reset zoom: Regions', 'Reset zoom: ' + (reset && name(reset)));

        // The frame player: its ▶ by its word, the slider by the frame column.
        const player = figureOf('cn-frames').querySelector('[data-aov-frame-for="cn-frames"]');
        const play = player.querySelector('.aov-frame-play'), slider = player.querySelector('.aov-frame-slider');
        check(name(play) === 'Play: Over time', 'play: ' + name(play));
        check(name(slider) === 't: Over time', 'slider: ' + name(slider));
        AoV.playFrames('cn-frames');
        await pause(50);
        check(name(play) === 'Pause: Over time', 'playing: ' + name(play));
        AoV.pauseFrames('cn-frames');
        await pause(50);
        check(name(play) === 'Play: Over time', 'paused: ' + name(play));

        // A plot without a caption: its switches read their own words.
        const bare = [...document.querySelectorAll('[data-aov-ribbon-view-for="cn-bare"], [data-aov-intervals-for="cn-bare"]')];
        check(bare.length === 3, bare.length + ' switches after the bare plot');
        check(bare.every(b => !b.hasAttribute('aria-label')), 'bare plot: ' + bare.map(name).join());
    } catch (error) {
        failures.push(error.stack || String(error));
    }
    const result = document.createElement('pre');
    result.id = 'aov-control-names-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.append(result);
    document.title = failures.length ? 'FAIL' : 'PASS';
})();
