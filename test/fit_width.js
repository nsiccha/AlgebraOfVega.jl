// Fixed vs responsive widths: a plot with an authored width renders at it and is
// not re-embedded when its container resizes; a default (container-sized) plot
// follows its container. A facet remap keeps each plot's sizing regime. A row
// of facet panels at its authored width that is wider than its frame gives up
// columns instead of scrolling (decision 011uy8g, test/fit_width_reflow.jl).
(async function () {
    const failures = [];
    let checks = 0;
    const check = (ok, message) => { checks++; if (!ok) failures.push(message); };
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
    async function ready(id, previous) {
        for (let i = 0; i < 300; i++) {
            const view = AoV.views[id];
            if (view && view !== previous && !AoV._inFlight[id]) return view;
            await pause(10);
        }
        throw new Error(id + ': embed did not complete');
    }
    // A container resize re-embeds after a 200ms debounce; wait it out.
    async function settle() { await pause(600); }
    // Sized by the runtime: it wrote the plot a width. A row of facet panels
    // at its authored width keeps a record without one, to see its overflow.
    const sized = id => typeof ((AoV._computedWidths || {})[id] || {}).width === 'number';

    try {
        const ids = ['fw-fixed-layered', 'fw-fixed-encfacet', 'fw-fixed-remap', 'fw-fit-layered', 'fw-fit-remap'];
        const views = {};
        for (const id of ids) views[id] = await ready(id);
        await settle();
        for (const id of ids) views[id] = AoV.views[id];

        // Authored widths are honoured: 180 for the view, 180 per cell for the
        // encoding facet (VL sizes top-level width per cell there).
        check(views['fw-fixed-layered'].width() === 180, 'fixed layered width ' + views['fw-fixed-layered'].width());
        check(!sized('fw-fixed-layered'), 'fixed layered was sized by the runtime');
        const cells = AoV._origSpecs['fw-fixed-encfacet'].width;
        check(cells === 180, 'fixed encoding facet cell width ' + cells);
        check(!sized('fw-fixed-encfacet'), 'fixed encoding facet was sized by the runtime');
        const canvasW = document.querySelector('#fw-fixed-encfacet canvas').clientWidth;
        check(canvasW > 360 && canvasW < 600,
            'fixed encoding facet rendered ' + canvasW + 'px wide (expected two 180px cells plus chrome)');
        // The default plot fills its 640px container.
        const fitW = views['fw-fit-layered'].width();
        check(sized('fw-fit-layered') && fitW > 500, 'fit layered width ' + fitW + ' did not follow its container');

        // Widen the encoding facet's container: a fixed row that fits is left
        // alone. The ResizeObserver hands each width change to
        // `_resizeReembed` after its debounce; headless virtual time delivers
        // no RO notifications after load, so call it the way the observer does.
        document.getElementById('wrap-fw-fixed-encfacet').style.width = '800px';
        check(AoV._resizeReembed('fw-fixed-encfacet') === false, 'fixed encoding facet asked to re-embed when widened');
        // Shrink every container: the responsive plot re-embeds, the fixed
        // layered plot does not, and the encoding facet, whose two 180px cells
        // and legend are wider than 420px, reflows into one column of 180px cells.
        for (const id of ids) document.getElementById('wrap-' + id).style.width = '420px';
        check(AoV._resizeReembed('fw-fixed-layered') === false, 'fixed layered asked to re-embed on resize');
        check(canvasW > 422, 'fixed encoding facet is only ' + canvasW + 'px wide: no overflow at 420px to test');
        check(AoV._resizeReembed('fw-fixed-encfacet') === true, 'fixed encoding facet wider than its frame did not reflow');
        check(AoV._resizeReembed('fw-fit-layered') === true, 'fit layered declined to re-embed on resize');
        await settle();
        check(AoV.views['fw-fixed-layered'] === views['fw-fixed-layered'], 'fixed layered re-embedded on resize');
        // Drawn as written at 420px first, then reflowed once that paint overflows.
        await ready('fw-fixed-encfacet', views['fw-fixed-encfacet']);
        await settle();
        const reflowed = AoV.views['fw-fixed-encfacet'];
        const encInfo = AoV._computedWidths['fw-fixed-encfacet'] || {};
        check(encInfo.kind === 'wrap' && encInfo.nCols === 1, 'fixed encoding facet at 420px: ' + JSON.stringify(encInfo));
        check(!sized('fw-fixed-encfacet'), 'fixed encoding facet was sized by the runtime when it reflowed');
        check(reflowed.signal('child_width') === 180, 'fixed encoding facet cells ' + reflowed.signal('child_width') + 'px after reflowing');
        const reflowedW = document.querySelector('#fw-fixed-encfacet canvas').clientWidth;
        check(reflowedW <= 422 && reflowedW > 180, 'fixed encoding facet rendered ' + reflowedW + 'px in a 420px frame');
        const fit = await ready('fw-fit-layered', views['fw-fit-layered']);
        check(fit !== views['fw-fit-layered'], 'fit layered did not re-embed on resize');
        check(fit.width() < fitW, 'fit layered width ' + fit.width() + ' did not shrink from ' + fitW);
        check(AoV.views['fw-fixed-layered'].width() === 180, 'fixed layered width changed on resize');

        // A column-facet remap keeps the regime: authored width → 180 cells;
        // container-sized → runtime-sized cells.
        for (const id of ['fw-fixed-remap', 'fw-fit-remap']) {
            const before = AoV.views[id];
            AoV.remapEncoding(id, {column: 'panel'});
            await ready(id, before);
        }
        const fixedSpec = AoV._cur['fw-fixed-remap'].spec;
        check(fixedSpec.facet && fixedSpec.facet.column, 'fixed remap did not facet');
        check(fixedSpec.spec && fixedSpec.spec.width === 180, 'fixed remap cell width ' + (fixedSpec.spec && fixedSpec.spec.width));
        check(!sized('fw-fixed-remap'), 'fixed remap was sized by the runtime');
        const fitSpec = AoV._cur['fw-fit-remap'].spec;
        check(fitSpec._aov && fitSpec._aov.fitWidth === true, 'fit remap lost its fitWidth marker');
        check(sized('fw-fit-remap') && AoV._computedWidths['fw-fit-remap'].kind === 'facet',
            'fit remap was not sized as a facet: ' + JSON.stringify(AoV._computedWidths['fw-fit-remap']));
        // And back: the fixed plot keeps its width, the fit one is responsive again.
        for (const id of ['fw-fixed-remap', 'fw-fit-remap']) {
            const before = AoV.views[id];
            AoV.remapEncoding(id, {column: null});
            await ready(id, before);
        }
        check(AoV.views['fw-fixed-remap'].width() === 180, 'fixed unwrap width ' + AoV.views['fw-fixed-remap'].width());
        check(AoV.views['fw-fit-remap'].width() > 300, 'fit unwrap width ' + AoV.views['fw-fit-remap'].width());
    } catch (error) {
        failures.push(error.stack || String(error));
    }
    const result = document.createElement('pre');
    result.id = 'aov-fit-width-results';
    result.textContent = JSON.stringify({checks, failures});
    document.body.append(result);
    document.title = failures.length ? 'FAIL' : 'PASS';
})();
