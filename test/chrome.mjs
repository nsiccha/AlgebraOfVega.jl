// Drive a local test page with real browser time over a private DevTools pipe.
import {spawn} from 'node:child_process';
import {once} from 'node:events';
import {pathToFileURL} from 'node:url';

const [binary, page, profile] = process.argv.slice(2);
if (!binary || !page || !profile) throw Error('usage: node DRIVER.mjs CHROME PAGE PROFILE');
export async function withPage(run, flags = []) {
    const env = {...process.env};
    delete env.DBUS_SESSION_BUS_ADDRESS;
    const browser = spawn(binary, [
        '--headless=new', '--no-sandbox', '--disable-gpu', ...flags,
        '--remote-debugging-pipe', '--window-size=1200,1600', '--user-data-dir='+profile
        // Chrome's helper processes outlive it for a moment and still write to the
        // profile. They hold this output open, so its end is the end of them all.
    ], {env, stdio: ['ignore', 'inherit', 'inherit', 'pipe', 'pipe']});
    const exited = once(browser, 'exit');
    let serial = 0, buffer = '';
    const pending = new Map();
    const errors = [];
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
    browser.stdio[4].setEncoding('utf8').on('data', data => {
        buffer += data;
        let end;
        while ((end = buffer.indexOf('\0')) >= 0) {
            const message = JSON.parse(buffer.slice(0, end));
            buffer = buffer.slice(end + 1);
            if (message.method === 'Log.entryAdded' && message.params.entry.level === 'error')
                errors.push(message.params.entry.text);
            if (message.method === 'Runtime.exceptionThrown')
                errors.push(message.params.exceptionDetails);
            if (message.method === 'Runtime.consoleAPICalled' && message.params.type === 'error')
                errors.push(message.params.args);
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
        const command = (method, params) => send(method, params, sessionId);
        async function evaluate(expression) {
            const {result, exceptionDetails} = await command('Runtime.evaluate', {
                expression, returnByValue: true, awaitPromise: true
            });
            if (exceptionDetails) throw Error(exceptionDetails.exception?.description || exceptionDetails.text);
            return result.value;
        }
        await command('Page.enable');
        await command('Log.enable');
        await command('Page.bringToFront');
        await command('Page.navigate', {url: pathToFileURL(page).href});
        async function waitFor(expression, milliseconds = 30000) {
            const deadline = Date.now() + milliseconds;
            while (Date.now() < deadline) {
                if (await evaluate(expression)) return;
                await new Promise(resolve => setTimeout(resolve, 50));
            }
            throw Error('Timed out waiting for ' + expression);
        }
        async function key(key, windowsVirtualKeyCode) {
            for (const type of ['keyDown', 'keyUp'])
                await command('Input.dispatchKeyEvent', {type, key, code:key, windowsVirtualKeyCode});
        }
        await run({command, evaluate, waitFor, key, errors});
    } finally {
        rejectPending(Error('browser closed'));
        browser.kill('SIGTERM');
        await exited;
    }
}
