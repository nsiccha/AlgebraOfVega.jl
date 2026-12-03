(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = () => new Promise(resolve => setTimeout(resolve, 10));
    function items(view) {
        const out = [];
        (function walk(n) {
            if (n.mark && n.mark.role === 'mark' && n.mark.marktype !== 'group' && n.datum) out.push(n);
            for (const child of n.items || []) walk(child);
        })(view.scenegraph().root);
        return out;
    }
    try {
        for (const [id, c] of Object.entries(LOG_POSITION_CASES)) {
            const view = new vega.View(vega.parse(vegaLite.compile(c.spec).spec), {renderer:'none'});
            try {
                await view.runAsync();
                const drawn = items(view);
                check(drawn.length === c.count, id + ': count ' + drawn.length);
                check(drawn.every(p => Number.isFinite(p.x) && Number.isFinite(p.y) && p.defined !== false), id + ': finite positions');
                if (c.axis) {
                    const scale = view.scale(c.axis), domain = scale.domain();
                    check(domain.every(v => Number.isFinite(v) && v > 0), id + ': positive domain ' + JSON.stringify(domain));
                    const actual = drawn.map(p => scale.invert(p[c.axis])).sort((a,b)=>a-b);
                    check(actual.length === c.values.length && actual.every((v,i)=>Math.abs(v-c.values[i])<1e-6), id + ': positioned values ' + JSON.stringify(actual));
                }
                const svg = await view.toSVG();
                check(!/NaN|Infinity/.test(svg), id + ': finite SVG coordinates');
            } finally { view.finalize(); }
        }
        for (let i=0;i<400 && (!AoV.views['log-live'] || AoV._inFlight['log-live']);i++) await pause();
        const live = [{x:1,y:2},{x:2,y:20},{x:3,y:200},{x:4,y:0},{x:5,y:-1}];
        AoV.updateData('log-live',live);
        for (let i=0;i<400;i++) {
            const view=AoV.views['log-live'];
            if (view && !AoV._inFlight['log-live'] && view.data('source_0').length===5) break;
            await pause();
        }
        const view=AoV.views['log-live']; await view.runAsync();
        check(view.data('source_0').length===5, 'live: all raw rows remain');
        check(view.data('source_0').some(r=>r.y===0) && view.data('source_0').some(r=>r.y===-1), 'live: raw invalid values remain available');
        const drawn=items(view);
        check(drawn.length===3 && drawn.every(p=>Number.isFinite(p.y)), 'live: positive marks survive');
        check(drawn.map(p=>p.datum.y).sort((a,b)=>a-b).join() === '2,20,200', 'live: new positive values drawn');
        check(view.scale('y').domain().every(v=>Number.isFinite(v)&&v>0), 'live: positive domain');
    } catch (e) { failures.push(String(e.stack || e)); }
    const pre=document.createElement('pre');pre.id='aov-log-positions';
    pre.textContent=JSON.stringify({checks,failures});document.body.appendChild(pre);
})();
