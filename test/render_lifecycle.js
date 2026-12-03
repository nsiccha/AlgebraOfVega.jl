(async () => {
  const checks = [], calls = [], errors = [];
  const original = window.vegaEmbed;
  const logError = console.error;
  console.error = (...args) => { errors.push(args.map(String).join(' ')); logError(...args); };
  let gate = false, rejectNext = false, throwNext = false, active = 0, maximum = 0;
  window.vegaEmbed = (target, spec, opts) => {
    if (throwNext) { throwNext = false; throw new Error("synchronous render failure"); }
    const call = { target, finalized: 0, opts, spec };
    calls.push(call);
    active++; maximum = Math.max(maximum, active);
    const fail = rejectNext; rejectNext = false;
    const start = () => fail ? Promise.reject(new Error('parity injected render failure')) : original(target, spec, opts);
    const ready = gate ? new Promise(resolve => { call.release = resolve; }) : Promise.resolve();
    call.promise = Promise.resolve().then(start).then(async result => {
      const finalize = result.finalize;
      result.finalize = () => { call.finalized++; return finalize(); };
      await ready;
      return result;
    }).finally(() => { active--; });
    return call.promise;
  };
  const check = (name, pass, observed) => checks.push({name, pass: !!pass, observed});
  const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
  const spec = {width: 240, height: 120, data: {values: [{x: 1, y: 2}, {x: 2, y: 3}]},
    mark: {type: 'point', style: 'aov-ink'}, encoding: {x: {field: 'x', type: 'quantitative'}, y: {field: 'y', type: 'quantitative'}},
    config: {style: {'aov-ink': {color: '#333'}}}};
  const observedErrors = [];
  document.addEventListener("aov:error", event => observedErrors.push(event.detail));
  const raw = JSON.stringify(spec);
  const options = {actions: false, renderer: 'svg'};
  const host = id => {
    const el = document.createElement('div'); el.id = id;
    el.style.cssText = 'color:rgb(60,60,67);background:white;width:600px';
    document.body.append(el); return el;
  };
  const settle = async () => { await pause(40); };
  const reset = () => { AoV.disposeWithin(document.body); document.querySelectorAll('div[id^="probe-"]').forEach(el => el.remove()); };
  try {
    let el = host('probe-control');
    await AoV.embed(el.id, spec, options);
    check('real Vega positive control draws SVG', !!el.querySelector('svg'), el.querySelectorAll('svg').length);
    check('raw caller spec remains unchanged', JSON.stringify(spec) === raw);
    check('SVG renderer and no actions preserved', calls.at(-1).opts.renderer === 'svg' && calls.at(-1).opts.actions === false);
    const count = calls.length;
    document.documentElement.classList.add('unrelated-class'); await pause(500);
    check('unrelated root class causes no redraw', calls.length === count, calls.length - count);
    const previous = calls.at(-1);
    el.style.color = 'rgb(201,209,217)'; el.style.background = 'rgb(30,30,30)'; AoV.refreshTheme(); await settle();
    check('settled theme redraw finalizes old view', previous.finalized === 1, previous.finalized);
    const darkCall = calls.at(-1);
    check('theme redraw uses host foreground', /201.*209.*217/.test(darkCall.opts.config.title.color), darkCall.opts.config.title.color);
    el.remove(); await settle();
    check('navigation removal finalizes settled view', darkCall.finalized === 1 && !AoV.views['probe-control'], darkCall.finalized);
    reset();

    el = host('probe-late'); gate = true;
    const latePromise = AoV.embed(el.id, spec, options); await settle();
    const late = calls.at(-1); el.remove(); await settle();
    late.release(); await latePromise; await settle();
    check('navigation disposes delayed embed completion', late.finalized === 1 && !AoV.views['probe-late'], late.finalized);
    gate = false; reset();

    el = host('probe-race'); gate = true; maximum = 0;
    const first = calls.length;
    const racing = AoV.embed(el.id, spec, options); await settle();
    for (const color of ['rgb(201,209,217)', 'rgb(60,60,67)', 'rgb(201,209,217)']) {
      el.style.color = color; AoV.refreshTheme(); await settle();
    }
    check('rapid theme changes serialize writes to one host', maximum === 1, {maximum, calls: calls.length - first});
    gate = false;
    for (const call of calls.slice(first)) call.release?.();
    await racing; await settle();
    check('theme requests coalesce to the latest state', calls.length - first === 2, calls.length - first);
    check('coalesced render reads the final host colour', /201.*209.*217/.test(calls.at(-1).opts.config.title.color));
    check('render queue releases after completion', !AoV._renderJobs?.[el.id]);
    reset();

    el = host('probe-error'); rejectNext = true;
    await AoV.embed(el.id, spec, options); await settle();
    check('initial render error is visible to the reader', /failure|error|unavailable/i.test(el.textContent), {text: el.textContent, logged: errors.some(x => x.includes('parity injected'))});
    reset();

    el = host('probe-redraw-error');
    await AoV.embed(el.id, spec, options);
    rejectNext = true; el.style.color = 'rgb(201,209,217)'; AoV.refreshTheme(); await settle();
    check('theme redraw error is visible to the reader', /failure|error|unavailable/i.test(el.textContent), {text: el.textContent, logged: errors.some(x => x.includes('parity injected'))});
    el.style.color = 'rgb(60,60,67)'; AoV.refreshTheme(); await settle();
    check('rendering recovers after failure on next theme change', !!el.querySelector('svg') && !!AoV.views[el.id]);
    check('render recovery removes the visible error', !el.querySelector('.aov-render-error'));
    check('both failures emit errors with the plot id and original Error', observedErrors.length === 2 &&
      observedErrors.every(e => e.id.startsWith('probe-') && e.error instanceof Error));
    reset();

    el = host('probe-sync-error'); throwNext = true;
    await AoV.embed(el.id, spec, options);
    check('synchronous renderer failure is visible', /synchronous render failure/.test(el.textContent));
    check('synchronous failure clears the in-flight counter', !AoV._inFlight[el.id]);
    check('synchronous failure emits an error', observedErrors.at(-1)?.id === el.id);
    await AoV.embed(el.id, spec, options);
    check('explicit retry clears the notice and draws', !!el.querySelector('svg') && !el.querySelector('.aov-render-error'));
    reset();

    el = host('probe-preparation-error');
    const fonts = AoV._fontsPending;
    AoV._fontsPending = () => Promise.reject(new Error('preparation failure <img src=x>'));
    await AoV.embed(el.id, spec, options);
    AoV._fontsPending = fonts;
    check('pre-render rejection is visible as text', /preparation failure <img src=x>/.test(el.textContent) && !el.querySelector('img'));
    check('pre-render rejection emits an error', observedErrors.at(-1)?.id === el.id);
    reset();

    el = host('probe-invalid-spec');
    const cyclic = {...spec}; cyclic.cycle = cyclic;
    await AoV.embed(el.id, cyclic, options);
    check('synchronous preparation failure is visible', !!el.querySelector('[role=alert]'));
    check('synchronous preparation failure emits an error', observedErrors.at(-1)?.id === el.id);
    reset();

    el = host('probe-superseded'); gate = true; maximum = 0;
    const start = calls.length;
    const initial = AoV.embed(el.id, spec, options); await settle();
    const newest = {...spec, mark: 'bar', data: {values: [{x: 4, y: 9}]}};
    const replaced = AoV.embed(el.id, newest, options);
    const superseded = calls.at(-1);
    check('new specs wait for the in-flight render', maximum === 1 && calls.length === start + 1);
    gate = false; superseded.release();
    await Promise.all([initial, replaced]); await settle();
    check('superseded result is finalized', superseded.finalized === 1);
    check('latest spec becomes the registered view', AoV._results[el.id]?.spec.mark === 'bar' && AoV.views[el.id]?.data('source_0')[0].x === 4);
    check('replacement never overlaps', maximum === 1);
    reset();

    el = host('probe-dispose-queued'); gate = true;
    const disposalStart = calls.length;
    const disposing = AoV.embed(el.id, spec, options); await settle();
    el.style.color = 'rgb(201,209,217)'; AoV.refreshTheme();
    AoV.dispose(el.id); const disposed = calls.at(-1);
    gate = false; disposed.release(); await disposing; await settle();
    check('disposal cancels a queued redraw', calls.length === disposalStart + 1 && !AoV.views[el.id]);
    check('disposal finalizes exactly once', disposed.finalized === 1);
    check('disposed queue is released', !AoV._renderJobs?.[el.id]);
    reset();

    el = host('probe-reused'); gate = true; maximum = 0;
    const oldRender = AoV.embed(el.id, spec, options); await settle();
    const oldCall = calls.at(-1); AoV.dispose(el.id);
    const reused = AoV.embed(el.id, newest, options); await settle();
    check('reusing a disposed host waits for late completion', calls.at(-1) === oldCall);
    gate = false; oldCall.release(); await Promise.all([oldRender, reused]);
    check('reused host shows the new data', AoV.views[el.id]?.data('source_0')[0].x === 4);
    check('reused host serializes and finalizes old result', maximum === 1 && oldCall.finalized === 1);
    reset();

    gate = true; maximum = 0;
    const left = host('probe-left'), right = host('probe-right');
    const independent = [AoV.embed(left.id, spec, options), AoV.embed(right.id, spec, options)];
    await settle();
    check('different hosts can render concurrently', maximum === 2);
    gate = false; calls.slice(-2).forEach(call => call.release()); await Promise.all(independent);
    reset();

    el = host('probe-boxplot');
    const box = {width: 240, height: 120, mark: {type: 'boxplot', ticks: true},
      data: {values: [1,2,3,4,5].map(y => ({group:'A', y}))},
      encoding: {x:{field:'group',type:'nominal'}, y:{field:'y',type:'quantitative'}}};
    // Static appearance choices; the shared host-ink resolution supplies both
    // themes without a consumer palette or theme observer.
    const boxOptions = {...options, config: {boxplot: {box: {color:'#4c78a8'},
      median: {color:'currentColor'}, rule: {color:'currentColor'}, ticks: {fill:'currentColor'}}}};
    const beforeBox = JSON.stringify([box, boxOptions]);
    const marks = view => {
      const found = []; (function walk(item) {
        if (item.mark?.role === 'mark' && ['rect', 'rule'].includes(item.mark.marktype)) found.push(item);
        (item.items || []).forEach(walk);
      })(view.scenegraph().root); return found;
    };
    for (const [label, colour] of [['light','rgb(60, 60, 67)'], ['dark','rgb(201, 209, 217)']]) {
      el.style.color = colour;
      await AoV.embed(el.id, box, boxOptions);
      const parts = marks(AoV.views[el.id]);
      const ink = colour.replace(/\s/g, '').replace('rgb(', 'rgba(').replace(')', ',1)');
      check(label + ' raw boxplot renders all parts', parts.length >= 6, parts.map(p=>[p.mark.marktype,p.fill,p.stroke]));
      check(label + ' raw boxplot neutral parts follow host ink', parts.filter(p => p.mark.marktype === 'rule').every(p => p.stroke === ink), parts.map(p=>p.stroke));
      check(label + ' raw boxplot median follows host ink', parts.some(p => p.mark.marktype === 'rect' && p.fill === ink), parts.map(p=>p.fill));
      const rects = [...el.querySelectorAll('g.mark-rect.role-mark > path')];
      const neutralRects = rects.filter(p => p.getAttribute('fill') !== '#4c78a8');
      check(label + ' raw boxplot SVG draws the box, median and both caps',
        rects.length === 4 && neutralRects.length === 3, rects.map(p=>p.getAttribute('fill')));
      check(label + ' raw boxplot SVG cap and median fills follow host ink',
        neutralRects.every(p => getComputedStyle(p).fill === colour), neutralRects.map(p=>getComputedStyle(p).fill));
    }
    const authored = {...box, config: {boxplot: {median: {color:'#cf5200'}, ticks: {fill:'#008855'}}}};
    await AoV.embed(el.id, authored, boxOptions);
    check('authored boxplot colour overrides host ink', marks(AoV.views[el.id]).some(p=>p.fill === '#cf5200'));
    check('authored boxplot cap fills override host ink',
      [...el.querySelectorAll('g.mark-rect.role-mark > path')].filter(p => p.getAttribute('fill') === '#008855').length === 2);
    check('raw boxplot spec and appearance options remain immutable', JSON.stringify([box, boxOptions]) === beforeBox);
    reset();
    check('all queues and counters clear after navigation', !Object.keys(AoV._renderJobs || {}).length && !Object.keys(AoV._inFlight).length);
  } catch (error) {
    checks.push({name: 'probe completed', pass: false, observed: String(error), stack: error.stack});
  }
  const output = document.createElement('pre'); output.id = 'aov-render-lifecycle-results';
  output.textContent = JSON.stringify({checks, failed: checks.filter(x => !x.pass).length, errors}, null, 2);
  document.body.append(output);
})();
