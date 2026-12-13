// Run the retention page with normal browser time. Fast-forwarding its timers
// can finish the GC checks before Blink updates layout, whose old fragments
// still reach detached SVG nodes and their Vega views.
import {withPage} from './chrome.mjs';

await withPage(async ({evaluate, waitFor}) => {
    await waitFor('!!document.getElementById("aov-view-retention-results")');
    console.log(await evaluate('document.documentElement.outerHTML'));
}, ['--js-flags=--expose-gc']);
