// The installer page (install.html): what the visitor sees. The work on the stick is in flasher.js.
import { InstallError, PLUS2_VENDOR, S3_VENDOR, install, loadPackage, stickFor } from './flasher.js?v=1.1.0';

// The firmware to install: a folder that installer/publish_web.sh has put online. Each release has its own, so a
// page that's still open never mixes two versions.
const FIRMWARE = 'downloads/firmware/2026-12-15-592d547/';

// Translated text for the chosen language (site.js loads it); English when there is none
const T = (s) => (window.zitroT ? window.zitroT(s) : s);
const $ = (id) => document.getElementById(id);

const states = ['Unsupported', 'Ready', 'Working', 'Done', 'Failed'];
function show(state) {
    states.forEach(s => $('state' + s).classList.toggle('hidden', s !== state));
}

const onLinux = /Linux|X11/.test(navigator.userAgent) && !/Android/.test(navigator.userAgent);
let working = false;

// An AI key from a buyer's personal link (install.html#k=<key>): after the install it goes to the stick over USB,
// as the Mac app's does. In the fragment, so it never reaches a server or its logs. Taken out of the address bar
// at once; kept in this tab only (sessionStorage), so "reload and try again" still has it. Never shown or logged.
const KEY_STORE = 'zitroLinkKey';
function linkKey() {
    try {
        const fromLink = new URLSearchParams(location.hash.slice(1)).get('k');
        if (fromLink !== null) {
            history.replaceState(null, '', location.pathname + location.search);
            if (/^\S{8,300}$/.test(fromLink)) sessionStorage.setItem(KEY_STORE, fromLink);
        }
        return sessionStorage.getItem(KEY_STORE);
    } catch (e) {
        return null;
    }
}
const key = linkKey();

function errorText(code) {
    switch (code) {
    case 'port-open': return T('Your browser couldn\'t open the stick\'s USB port. Close Arduino and any other program that talks to the stick, then try again.');
    case 'wrong-board': return T('This isn\'t an M5StickC PLUS2 or an M5Stack StickS3. Nothing was changed on it.');
    case 'unplugged': return T('The connection to the stick was lost. Check the cable and try again.');
    case 'stalled': return T('The stick stopped responding. Unplug it, reload this page and try again.');
    case 'verify-failed': return T('The stick\'s memory didn\'t match after writing. Try again with another USB cable.');
    case 'download-failed':
    case 'firmware-damaged': return T('Zitro couldn\'t be downloaded completely. Nothing was changed on your stick. Check your internet connection and try again.');
    case 'no-answer': return T('The stick didn\'t answer. Unplug it, plug it in again and try once more.');
    default: return T('The transfer to the stick was interrupted. Try again: your stick can always be installed anew.');
    }
}

function progress(text, share) {
    $('workingText').textContent = text;
    const bar = $('installBar');
    bar.classList.toggle('is-waiting', share === null);
    if (share === null) {
        bar.removeAttribute('aria-valuenow');
    } else {
        const percent = Math.round(share * 100);
        bar.setAttribute('aria-valuenow', percent);
        bar.firstElementChild.style.width = percent + '%';
    }
}

function log(line) {
    $('installLog').textContent += line + '\n';
}

async function start() {
    if (working) return;
    let port;
    try {
        // Only the two sticks' USB chips: other devices don't even show up in the list
        port = await navigator.serial.requestPort({ filters: [{ usbVendorId: PLUS2_VENDOR }, { usbVendorId: S3_VENDOR }] });
    } catch (e) {
        show('Ready');
        $('notChosen').classList.remove('hidden');
        return;
    }

    working = true;
    $('notChosen').classList.add('hidden');
    $('installLog').textContent = '';
    $('installDetails').classList.remove('hidden');
    show('Working');
    const stick = stickFor(port);
    try {
        if (!stick) throw new InstallError('wrong-board');
        progress(T('Getting Zitro…'), null);
        const { firmware, images } = await loadPackage(stick, new URL(FIRMWARE, location.href));
        log(`${stick.name}, Zitro ${firmware}`);
        const { running, settings } = await install({
            port, stick, images, log,
            settings: key ? { provider: 'openai', apiKey: key } : null,
            onStep: (step) => {
                if (step === 'connecting') progress(T('Connecting to the stick…'), null);
                if (step === 'writing') progress(T('Writing Zitro…'), 0);
                if (step === 'restarting') progress(T('Starting Zitro…'), 1);
            },
            onProgress: (share) => progress(T('Writing Zitro…'), share)
        });
        // Not heard from Zitro after the restart: point to the power button
        $('notStarted').classList.toggle('install-hint', !running);
        if (key) {
            const sent = settings === 'ok';
            if (sent) sessionStorage.removeItem(KEY_STORE);
            $('keyResult').textContent = sent
                ? T('Your AI key is on the stick too. Now connect Zitro to your WiFi: join the WiFi called "zitro" with your phone or computer and open zitro.local.')
                : T('Zitro is on your stick, but your AI key didn\'t arrive. Press the power button once, wait for the Zitro logo and click "Install on another stick", then install once more.');
            $('keyResult').classList.toggle('install-hint', !sent);
            $('keyResult').classList.remove('hidden');
            $('doneNew').classList.add('hidden');
        }
        show('Done');
    } catch (error) {
        console.error(error);
        log(String(error && error.message || error));
        const code = error instanceof InstallError ? error.code : '';
        $('errorText').textContent = errorText(code);
        $('helpLinux').classList.toggle('hidden', !(onLinux && code === 'port-open'));
        $('helpS3').classList.toggle('hidden', !(stick && stick.board === 'sticks3'
            && ['no-answer', 'unplugged', 'stalled', 'port-open', 'transfer-failed'].includes(code)));
        show('Failed');
    } finally {
        working = false;
    }
}

if (key) {
    // site.js loads the translation after this runs: write the line again once the page's language is set
    const keyReady = () => { $('keyReady').textContent = T('Your personal AI key from the e-mail is ready: it goes onto the stick right after the install.'); };
    keyReady();
    new MutationObserver(keyReady).observe(document.documentElement, { attributes: true, attributeFilter: ['lang'] });
    $('keyReady').classList.remove('hidden');
}

if (!('serial' in navigator)) {
    show('Unsupported');
} else {
    $('installBtn').addEventListener('click', start);
    $('retryBtn').addEventListener('click', start);
    $('againBtn').addEventListener('click', () => {
        $('installDetails').classList.add('hidden');
        show('Ready');
    });
}

window.addEventListener('beforeunload', (e) => {
    if (working) e.preventDefault();
});

document.querySelectorAll('[data-copy]').forEach(button => button.addEventListener('click', async () => {
    const code = $(button.dataset.copy);
    try {
        await navigator.clipboard.writeText(code.textContent);
        button.textContent = T('Copied');
    } catch (e) {
        getSelection().selectAllChildren(code);  // No clipboard: at least select it
    }
}));
