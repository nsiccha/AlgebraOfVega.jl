// A figure whose x is a function's value: it draws the value, keeps its rows when
// a page sends the table's own columns only, and takes rows that bring the value.
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks += 1; if (!ok) failures.push(message); };
    const pause = () => new Promise(r => setTimeout(r, 20));
    const errors = [], original = console.error;
    console.error = (...args) => { errors.push(args.map(String).join(' ')); original.apply(console, args); };
    try {
        for (let i = 0; i < 300 && !(AoV.views.computed && !AoV._inFlight.computed); i++) await pause();
        const view = AoV.views.computed;
        const xs = () => {
            const got = [];
            (function walk(it) {
                if (it.mark && it.mark.marktype === 'symbol' && it.datum && 'x' in it.datum)
                    got.push(view.scale('x').invert(it.x));
                (it.items || []).forEach(walk);
            })(view.scenegraph().root);
            return got.map(v => Math.round(v * 100) / 100).join();
        };
        check(xs() === '2,4,6', 'draws the doubled values, got ' + xs());
        AoV.updateData('computed', [{x: 5, y: 1}, {x: 6, y: 2}]);
        for (let i = 0; i < 10; i++) await pause();
        check(errors.length === 1 && errors[0].includes('x_computed'), 'names the missing column: ' + errors.join(' | '));
        check(xs() === '2,4,6', 'keeps its rows, got ' + xs());
        AoV.updateData('computed', [{x: 1.5, y: 1, x_computed: 3}, {x: 2.5, y: 2, x_computed: 5}]);
        for (let i = 0; i < 10; i++) await pause();
        check(errors.length === 1, 'takes rows that bring the value: ' + errors.join(' | '));
        check(xs() === '3,5', 'draws the new values, got ' + xs());
    } catch (e) { failures.push('driver: ' + String(e && e.stack || e)); }
    const pre = document.createElement('pre');
    pre.id = 'aov-computed-results';
    pre.textContent = JSON.stringify({checks, failures});
    document.body.appendChild(pre);
})();
