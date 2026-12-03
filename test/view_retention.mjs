// Run the retention page with normal browser time. Fast-forwarding its timers
// can finish the GC checks before Blink updates layout, whose old fragments
// still reach detached SVG nodes and their Vega views.
import {spawn} from 'node:child_process';
import {once} from 'node:events';
import {pathToFileURL} from 'node:url';

const [binary, page, profile] = process.argv.slice(2);
if (!binary || !page || !profile) throw Error('usage: node view_retention.mjs CHROME PAGE PROFILE');
const env = {...process.env};
delete env.DBUS_SESSION_BUS_ADDRESS;
const browser = spawn(binary, [
    '--headless=new', '--no-sandbox', '--disable-gpu', '--js-flags=--expose-gc',
    '--remote-debugging-pipe', '--window-size=1200,1600', '--user-data-dir='+profile
], {env, stdio: ['ignore', 'ignore', 'inherit', 'pipe', 'pipe']});
const exited = once(browser, 'exit');
let serial = 0, buffer = '';
const pending = new Map();
function rejectPending(error) {
    for (const request of pending.values()) {
        clearTimeout(request.timer);
        request.reject(error);
    }
    pending.clear();
}
browser.on('error', rejectPending);
browser.on('exit', (code, signal) => rejectPending(Error(`Chrome exited: ${code ?? signal}`)));
browser.stdio[3].on('error', rejectPending);
browser.stdio[4].on('data', data => {
    buffer += data;
    let end;
    while ((end = buffer.indexOf('\0')) >= 0) {
        const message = JSON.parse(buffer.slice(0, end));
        buffer = buffer.slice(end + 1);
        const request = pending.get(message.id);
        if (request) {
            clearTimeout(request.timer);
            pending.delete(message.id);
            message.error ? request.reject(Error(JSON.stringify(message.error))) : request.resolve(message.result);
        }
    }
});
function send(method, params = {}, sessionId) {
    return new Promise((resolve, reject) => {
        const id = ++serial;
        const timer = setTimeout(() => {
            pending.delete(id);
            reject(Error('timeout '+method));
        }, 10000);
        pending.set(id, {resolve, reject, timer});
        browser.stdio[3].write(JSON.stringify({id, method, params, ...(sessionId ? {sessionId} : {})})+'\0');
    });
}
try {
    const {targetId} = await send('Target.createTarget', {url: 'about:blank'});
    const {sessionId} = await send('Target.attachToTarget', {targetId, flatten: true});
    await send('Page.enable', {}, sessionId);
    await send('Page.bringToFront', {}, sessionId);
    await send('Page.navigate', {url: pathToFileURL(page).href}, sessionId);
    const deadline = Date.now() + 30000;
    let complete = false;
    while (Date.now() < deadline) {
        const response = await send('Runtime.evaluate', {
            expression: '!!document.getElementById("aov-view-retention-results")', returnByValue: true
        }, sessionId);
        if (response.result.value) { complete = true; break; }
        await new Promise(resolve => setTimeout(resolve, 50));
    }
    if (!complete) throw Error('retention fixture did not finish in 30 seconds');
    const response = await send('Runtime.evaluate', {
        expression: 'document.documentElement.outerHTML', returnByValue: true
    }, sessionId);
    console.log(response.result.value);
} finally {
    rejectPending(Error('browser closed'));
    browser.kill('SIGTERM');
    await exited;
}
