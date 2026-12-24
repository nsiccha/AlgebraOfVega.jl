// Run the legend page with normal browser time. On a simulated clock
// (`--virtual-time-budget`) Chrome now and then stopped on GitHub with the page
// half done. `chrome_output` ends a page that never finishes and says how far
// it got, so the wait here has no limit of its own.
import {withPage} from './chrome.mjs';

await withPage(async ({evaluate, waitFor}) => {
    await waitFor('!!document.getElementById("aov-legend-results")', Infinity);
    console.log(await evaluate('document.getElementById("aov-legend-results").outerHTML'));
}, ['--enable-logging=stderr']);
