// The installer page (install.html): what the visitor sees. The work on the stick is in flasher.js.
import { InstallError, PLUS2_VENDOR, S3_VENDOR, install, loadPackage, sendSettingsOnly, stickFor } from './flasher.js?v=1.1.0';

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
let key = linkKey();
// Only with the visitor's say-so: anyone can send a link, and a key from a stranger would put the stick on the
// stranger's account. The box is unticked until the visitor ticks it, and shows the key's last 4 characters
const useKey = () => !!key && $('useKey').checked;

/** Once the key is on the stick, or the visitor drops it: gone from the tab, later installs send nothing. */
function forgetKey() {
    key = null;
    try { sessionStorage.removeItem(KEY_STORE); } catch (e) { /* private mode */ }
    $('useKey').checked = false;
    $('keyChoice').classList.add('hidden');
}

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

/** What the Done state says about the key from the link; a StickS3 can get it again without a new install. */
function keyOutcome(settings, canResend) {
    const sent = settings === 'ok';
    if (sent) forgetKey();
    $('keyResult').textContent = sent
        ? T('Your AI key is on the stick too. Now connect Zitro to your WiFi: join the WiFi called "zitro" with your phone or computer and open zitro.local.')
        : canResend
            ? T('Zitro is on your stick, but your AI key hasn\'t arrived yet. Wait until the Zitro logo shows (screen still dark? press the power button once), then click "Send my key".')
            : T('Zitro is on your stick, but your AI key couldn\'t be sent to this stick. Join the WiFi called "zitro" and open zitro.local to set it up, or reply to our e-mail.');
    $('keyResult').classList.toggle('install-hint', !sent);
    $('keyResult').classList.remove('hidden');
    $('keyBtn').textContent = T('Send my key');
    $('keyBtn').classList.toggle('hidden', sent || !canResend);
    $('doneNew').classList.add('hidden');
}

async function resendKey() {
    if (working || !key) return;
    let port = (await navigator.serial.getPorts()).find(p => p.getInfo().usbVendorId === S3_VENDOR);
    if (!port) {
        try {
            port = await navigator.serial.requestPort({ filters: [{ usbVendorId: S3_VENDOR }] });
        } catch (e) {
            return;
        }
    }
    working = true;
    $('keyBtn').disabled = true;
    $('keyResult').textContent = T('Sending your key…');
    try {
        const result = await sendSettingsOnly({ port, settings: { provider: 'openai', apiKey: key } });
        log(`Settings: ${result}`);
        keyOutcome(result, true);
    } catch (error) {
        log(String(error && error.message || error));
        keyOutcome('no-answer', true);
    } finally {
        working = false;
        $('keyBtn').disabled = false;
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
            settings: useKey() ? { provider: 'openai', apiKey: key } : null,
            onStep: (step) => {
                if (step === 'connecting') progress(T('Connecting to the stick…'), null);
                if (step === 'writing') progress(T('Writing Zitro…'), 0);
                if (step === 'restarting') progress(T('Starting Zitro…'), 1);
            },
            onProgress: (share) => progress(T('Writing Zitro…'), share)
        });
        // Not heard from Zitro after the restart: point to the power button
        $('notStarted').classList.toggle('install-hint', !running);
        if (settings) keyOutcome(settings, stick.board === 'sticks3');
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
    const keyText = () => {
        $('keyLabel').textContent = T('This link also puts an AI key on your stick, ending in …{end}. Tick this only if the link is from your own Zitro order.')
            .replace('{end}', key ? key.slice(-4) : '');
    };
    keyText();
    new MutationObserver(keyText).observe(document.documentElement, { attributes: true, attributeFilter: ['lang'] });
    $('keyChoice').classList.remove('hidden');
}

if (!('serial' in navigator)) {
    show('Unsupported');
} else {
    $('installBtn').addEventListener('click', start);
    $('keyBtn').addEventListener('click', resendKey);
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
