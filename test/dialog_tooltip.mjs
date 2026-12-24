// Run the dialog page with normal browser time: Chrome sends a dialog's `close`
// with the next frame, which a simulated clock need not draw. `chrome_output`
// ends a page that never finishes.
import {withPage} from './chrome.mjs';

await withPage(async ({evaluate, waitFor}) => {
    await waitFor('!!document.getElementById("aov-dialog-tooltip-results")', Infinity);
    console.log(await evaluate('document.getElementById("aov-dialog-tooltip-results").outerHTML'));
}, ['--enable-logging=stderr']);
