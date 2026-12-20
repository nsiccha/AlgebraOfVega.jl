// Driver for test/after_paint.jl. It runs first in the body, before any
// script AoV emits, so it sees whether the runtime existed while the page
// parsed and every warning or error from then on. `window.AOV_AP_MODE` is
// 'after_paint' or 'blocking'. It writes `{checks, failures}` into
// <pre id="aov-after-paint-results">.
(function () {
    var mode = window.AOV_AP_MODE;
    var aovAtParse = typeof window.AoV;
    // An after-paint page's scripts wait for the first frame, which comes in real
    // time. Chrome could run through its whole virtual time budget before it and
    // exit without a report, so this one wait ends after 100 virtual ms at most.
    if (mode === 'after_paint') {
        var frame = window.requestAnimationFrame;
        window.requestAnimationFrame = function (fn) {
            window.requestAnimationFrame = frame;
            var ran = false;
            function go(t) { if (!ran) { ran = true; fn(t); } }
            setTimeout(function () { go(performance.now()); }, 100);
            return frame.call(window, go);
        };
    }
    var logged = [];
    ['warn', 'error'].forEach(function (k) {
        var o = console[k];
        console[k] = function () {
            logged.push(k + ': ' + Array.prototype.join.call(arguments, ' '));
            return o.apply(console, arguments);
        };
    });
    window.addEventListener('error', function (e) {
        logged.push('error event: ' + (e.message || (e.target && (e.target.src || e.target.href))));
    }, true);
    window.addEventListener('unhandledrejection', function (e) {
        logged.push('unhandled rejection: ' + (e.reason && e.reason.message || e.reason));
    });

    var checks = 0, failures = [];
    function check(ok, msg) { checks++; if (!ok) failures.push(msg); }
    function sleep(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }
    async function until(test, ms) {
        var t0 = Date.now();
        while (Date.now() - t0 < (ms || 4000)) {
            try { if (test()) return true; } catch (e) { /* not yet */ }
            await sleep(50);
        }
        try { return !!test(); } catch (e) { return false; }
    }
    function drawn(id) {
        var el = document.getElementById(id);
        return !!(window.AoV && AoV.views[id] && !AoV._inFlight[id] && el &&
            el.querySelector('canvas.marks, svg.marks'));
    }
    function rows(id) { return AoV.views[id].data('source_0').length; }

    async function run() {
        // The mode really is what the page says: under after_paint the
        // runtime had not run when the body's scripts did.
        if (mode === 'after_paint') {
            check(aovAtParse === 'undefined', 'the runtime already existed while the page parsed: ' + aovAtParse);
            check(!!document.getElementById('htmxo-scripts'), 'no htmxo-scripts template');
        } else {
            check(aovAtParse === 'object', 'the runtime did not exist while the page parsed: ' + aovAtParse);
            check(!document.getElementById('htmxo-scripts'), 'a blocking page has an htmxo-scripts template');
        }
        check(typeof window.AoV === 'object' && typeof AoV.embed === 'function', 'no runtime after htmxoReady');

        // Figures from the page itself: in the shown tab, in the hidden one,
        // and one whose rows a script right after it replaced.
        var ids = ['ap-caption', 'ap-hidden', 'ap-update'];
        var all = await until(function () { return ids.every(drawn); });
        ids.forEach(function (id) { check(drawn(id), id + ' was not drawn'); });
        check(all && rows('ap-caption') === 4, 'ap-caption rows: ' + (all && rows('ap-caption')));
        check(all && rows('ap-update') === 6, 'update_data during the parse did not apply: ' + (all && rows('ap-update')));
        // The picker registered its assignment for update_spec.
        check(typeof (AoV._pickers || {})['ap-caption'] === 'function', 'the picker did not register');
        // vega_head(actions=true) read by vega_controls().
        var toggle = document.querySelector('.aov-actions-toggle');
        check(toggle && toggle.checked === true, 'the actions toggle missed vega_head(actions=true)');
        // Cell charts in the table.
        var cells = Array.prototype.slice.call(document.querySelectorAll('.aov-cell'));
        var cellsDrawn = await until(function () {
            return cells.length === 3 && cells.every(function (el) { return AoV._cellViews && AoV._cellViews.has(el); });
        });
        check(cellsDrawn, 'cell charts drawn: ' + cells.filter(function (el) {
            return AoV._cellViews && AoV._cellViews.has(el); }).length + ' of ' + cells.length);
        // The explorer widget.
        check(await until(function () { return drawn('explorer-plot'); }), 'the explorer did not draw');

        // Brought by htmx after load: a figure, then its rows and a new spec
        // for a page figure.
        check(await until(function () { return drawn('ap-swapped'); }), 'the swapped figure was not drawn');
        check(drawn('ap-swapped') && rows('ap-swapped') === 5, 'ap-swapped rows: ' + (drawn('ap-swapped') && rows('ap-swapped')));
        document.body.dispatchEvent(new Event('ap-next'));
        check(await until(function () { return drawn('ap-swapped') && rows('ap-swapped') === 7; }),
            'update_data after load did not apply: ' + (drawn('ap-swapped') && rows('ap-swapped')));
        check(await until(function () { return drawn('ap-update') && rows('ap-update') === 8; }),
            'update_spec after load did not apply: ' + (drawn('ap-update') && rows('ap-update')));

        // The hidden tab's figure fills its panel once shown.
        var tab = document.querySelector('.tabset [role=tab][data-tab-name="detail"]');
        check(!!tab, 'no detail tab');
        if (tab) tab.click();
        check(await until(function () {
            var el = document.getElementById('ap-hidden');
            var d = el && el.querySelector('canvas.marks, svg.marks');
            return d && d.clientWidth > 450;
        }), 'the hidden figure did not fill its panel once shown');

        await sleep(300);
        check(logged.length === 0, 'console: ' + logged.join(' | '));
    }

    function report() {
        var pre = document.getElementById('aov-after-paint-results') || document.createElement('pre');
        pre.id = 'aov-after-paint-results';
        pre.textContent = JSON.stringify({checks: checks, failures: failures});
        document.body.appendChild(pre);
    }
    window.addEventListener('load', function () {
        // A page without htmxoReady is not an HTMXObjects page: fail loudly.
        if (typeof window.htmxoReady !== 'function') {
            check(false, 'no htmxoReady on the page');
            return report();
        }
        htmxoReady(function () {
            run().catch(function (e) { check(false, 'driver threw: ' + (e && e.stack || e)); }).then(report);
        });
    });
})();
