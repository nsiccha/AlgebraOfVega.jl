(async function() {
    'use strict';
    var failures = [], checks = 0, baselines = {};
    function check(ok, label, detail) {
        checks++;
        if (!ok) failures.push({label:label, detail:detail});
    }
    function geometry(node, out) {
        out = out || [];
        if (node.mark && node.mark.role === 'mark' && node.mark.marktype !== 'group' && node.datum) {
            var r = {type:node.mark.marktype};
            ['x', 'x2', 'y', 'y2', 'width', 'height', 'opacity', 'size'].forEach(function(k) {
                if (typeof node[k] === 'number') r[k] = Math.round(node[k] * 1e6) / 1e6;
            });
            ['fill', 'stroke'].forEach(function(k) {
                if (typeof node[k] === 'string') r[k] = node[k];
            });
            out.push(r);
        }
        (node.items || []).forEach(function(i) { geometry(i, out); });
        return out;
    }
    function dataItems(node, out) {
        out = out || [];
        if (node.mark && node.mark.role === 'mark' && node.mark.marktype !== 'group' && node.datum) out.push(node);
        (node.items || []).forEach(function(i) { dataItems(i, out); });
        return out;
    }
    for (var c of window.literalCases) {
        var view, errors = [], label = c.kind + (c.literal ? ' literal' : ' normal') + (c.name || '');
        try {
            var spec = c.spec, original = JSON.stringify(spec);
            if (c.kind === 'remap') {
                AoV._origSpecs[label] = spec;
                var mapping = {x:c.fields[1], y:c.fields[0], color:c.fields[2], column:c.fields[2], _dimensions:[c.fields[2]]};
                var before = JSON.stringify(mapping);
                spec = AoV._remappedSpec(label, mapping);
                check(before === JSON.stringify(mapping) && original === JSON.stringify(c.spec), label + ' caller unchanged');
                delete AoV._origSpecs[label];
            }
            var logger = vega.logger();
            logger.error = function() { errors.push(Array.from(arguments).map(String).join(' ')); return logger; };
            var compiled = vegaLite.compile(spec).spec;
            if (c.kind === 'legend-zoom') AoV._legendZoomPatch(compiled);
            view = new vega.View(vega.parse(compiled), {renderer:'none', logger:logger});
            await view.runAsync();
            if (c.kind === 'selected') {
                var param = spec.params.find(function(p) { return p.bind && p.bind.input === 'select'; });
                await view.signal(param.name, 'A').runAsync();
            }
            var marks = geometry(view.scenegraph().root);
            check(!errors.length, label + ' dataflow errors', errors);
            if (c.kind === 'geoshape') {
                check(dataItems(view.scenegraph().root).some(function(i) { return i.datum.__geometry__ && i.datum.__geometry__.geometry; }), label + ' joined geometry');
            } else check(marks.length > 0 && marks.some(function(m) { return Number.isFinite(m.x) && Number.isFinite(m.y); }), label + ' positioned marks', marks.length);
            if (c.kind === 'flatten') {
                // The other marks are the transparent hover cells, one per point.
                var points = marks.filter(function(m) { return m.type === 'symbol'; }).length;
                check(points === 24, label + ' one point per list element', points);
            }
            if (c.kind === 'spelling') {
                check(dataItems(view.scenegraph().root).some(function(i) { return i.datum[c.name] === 2 && Number.isFinite(i.x); }), label + ' literal value');
            } else if (c.literal) {
                check(JSON.stringify(marks) === JSON.stringify(baselines[c.kind]), label + ' same geometry', {normal:baselines[c.kind], literal:marks});
            } else baselines[c.kind] = marks;
            if (c.kind === 'line' || c.kind === 'bands' || c.kind === 'panel-labels') {
                var plan = AoV._readoutPlan(spec), scopes = AoV._readoutScopes(view, plan);
                var items = [].concat.apply([], scopes.map(function(s) { return AoV._readoutItems(plan, s); }));
                var entries = AoV._readoutEntries(view, plan, items.filter(function(i) { return i.value === 1; }));
                check(entries.length > 0, label + ' readout has values', entries);
            }
            if (c.kind === 'legend-zoom') {
                var zoomPlan = AoV._legendZoomPlan(compiled), selected = {};
                selected[spec.encoding.color.field] = ['A'];
                var extents = AoV._legendZoomExtents(view, zoomPlan, selected);
                check(extents && Object.keys(extents).length > 0, label + ' selected legend extents', extents);
                check(extents && Object.keys(extents).some(function(k) { return k.endsWith('|P1'); }) &&
                    Object.keys(extents).some(function(k) { return k.endsWith('|P2'); }), label + ' zoom keys use panel values', extents);
                await view.signal(AoV._LEGEND_ZOOM, extents).runAsync();
                check(JSON.stringify(geometry(view.scenegraph().root)) !== JSON.stringify(marks), label + ' panel domains apply');
            }
        } catch (error) { check(false, label + ' exception', error.message); }
        finally { if (view) view.finalize(); }
    }
    // Raw Vega-Lite paths and deliberately literal keys coexist.
    var raw = {data:{values:[{a:{b:1}, 'a.b':8, y:2}, {a:{b:3}, 'a.b':9, y:4}]}, mark:'point',
        encoding:{x:{field:'a.b', type:'quantitative'}, y:{field:'y', type:'quantitative'}}};
    var copy = JSON.stringify(raw), host = document.createElement('div');
    host.id = 'literal-raw-path'; document.body.appendChild(host);
    AoV.embed(host.id, raw, {renderer:'svg'});
    var rawView = await new Promise(function(resolve) { AoV.whenReady(host.id, resolve); });
    check(JSON.stringify(raw) === copy, 'raw Vega-Lite spec unchanged');
    check(rawView.scale('x').domain()[1] < 8, 'raw path still reads nested values', rawView.scale('x').domain());
    AoV.dispose(host.id); host.remove();
    // The live API receives column names and new rows, not field references.
    var live = window.literalCases.find(function(c) { return c.literal && c.kind === 'scatter'; });
    var liveSpec = JSON.parse(JSON.stringify(live.spec)), liveBefore = JSON.stringify(liveSpec);
    host = document.createElement('div'); host.id = 'literal-live'; document.body.appendChild(host);
    await AoV.embed(host.id, liveSpec, {renderer:'svg'});
    var liveView = AoV.views[host.id], f = live.fields;
    var labelA = Array.from(host.querySelectorAll('.role-legend-label text')).find(function(n) { return n.textContent === 'A'; });
    check(!!labelA, 'live literal legend label');
    if (labelA) {
        labelA.dispatchEvent(new MouseEvent('click', {bubbles:true}));
        await new Promise(function(resolve) { setTimeout(resolve, 10); });
        await liveView.runAsync();
        var points = dataItems(liveView.scenegraph().root).filter(function(i) { return i.mark.marktype === 'symbol' && i.datum[f[2]] === 'B'; });
        check(points.length > 0 && points.every(function(i) { return i.opacity <= 0.15; }), 'live legend click dims other literal group');
    }
    var columns = {}; columns[f[0]] = [4, 5]; columns[f[1]] = [8, 10]; columns[f[2]] = ['A', 'B'];
    var wire = {n:2, columns:columns}, wireBefore = JSON.stringify(wire);
    AoV.updateData(host.id, wire); await liveView.runAsync();
    check(liveView.data('source_0').length === 2 && liveView.data('source_0')[1][f[0]] === 5, 'live literal columnar update');
    check(JSON.stringify(wire) === wireBefore && JSON.stringify(liveSpec) === liveBefore, 'live update preserves caller objects');
    var map = {x:f[1], y:f[0], color:f[2], _dimensions:[f[2]]}, mapBefore = JSON.stringify(map);
    AoV.remapEncoding(host.id, map);
    for (var attempt = 0; attempt < 100 && (AoV.views[host.id] === liveView || AoV._inFlight[host.id]); attempt++) {
        await new Promise(function(resolve) { setTimeout(resolve, 10); });
    }
    liveView = AoV.views[host.id];
    check(JSON.stringify(map) === mapBefore, 'live picker keeps caller column names');
    check(liveView && dataItems(liveView.scenegraph().root).some(function(i) { return i.datum[f[1]] === 10 && Number.isFinite(i.x); }), 'live picker keeps updated literal rows');
    AoV.dispose(host.id); host.remove();
    var key = 'a"b\\c', filter = 'datum[' + JSON.stringify(key) + '] === "A"';
    check(AoV._placementFields({transform:[{filter:filter}]})[key], 'filter placement reads decoded quoted key');
    var pre = document.createElement('pre');
    pre.id = 'aov-literal-results'; pre.textContent = JSON.stringify({checks:checks, failures:failures});
    document.body.appendChild(pre);
})().catch(function(error) {
    var pre = document.createElement('pre'); pre.id = 'aov-literal-results';
    pre.textContent = JSON.stringify({checks:0, failures:[error.message]}); document.body.appendChild(pre);
});
