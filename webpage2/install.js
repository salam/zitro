// The installer page (install.html): what the visitor sees. The work on the stick is in flasher.js.
import { InstallError, PLUS2_VENDOR, S3_VENDOR, install, loadPackage, sendSettingsOnly, stickFor } from './flasher.js?v=1.2.0';

// The firmware to install: a folder that installer/publish_web.sh has put online. Each release has its own, so a
// page that's still open never mixes two versions.
const FIRMWARE = 'downloads/firmware/2026-12-24-c3f6097/';

// Translated text for the chosen language (site.js loads it); English when there is none
const T = (s) => (window.zitroT ? window.zitroT(s) : s);
const $ = (id) => document.getElementById(id);

const states = ['Unsupported', 'Ready', 'Working', 'Done', 'Failed'];
function show(state) {
    states.forEach(s => $('state' + s).classList.toggle('hidden', s !== state));
}

const onLinux = /Linux|X11/.test(navigator.userAgent) && !/Android/.test(navigator.userAgent);
let working = false;

// ---------- WiFi and AI key ----------

// Per AI service: the setting its key goes into (docs/CONFIG_HANDOVER.md) and what else it needs
const SERVICES = {
    openai: { key: 'apiKey', also: [] },
    anthropic: { key: 'claudeKey', also: [] },
    infomaniak: { key: 'ikKey', also: ['ikProduct'] },
    custom: { key: 'customKey', also: ['customUrl', 'customModel'] }
};
const SECRETS = ['wifiPassword', 'aiKey', 'voiceKey'];
const FIELDS = ['wifiName', ...SECRETS, 'customUrl', 'customModel', 'ikProduct'];
const bytes = (text) => new TextEncoder().encode(text).length;

/**
 * What the visitor typed, as settings for the firmware, and what's wrong with it ({ field: text }). The same rules as
 * the firmware's (provisioningError in ai_payload.ino), which checks again; lengths count in bytes. Empty fields are
 * left out, so the stick keeps what it has: the service too, unless there's a key for it.
 */
function typedSettings() {
    const settings = {}, errors = {};
    // Spaces count in a WiFi's name and password
    const ssid = $('wifiName').value, password = $('wifiPassword').value;
    if (bytes(ssid) > 32) errors.wifiName = T('A WiFi name has at most 32 characters.');
    if (!ssid && password) errors.wifiName = T('Enter the name of your WiFi too.');
    if (password && (bytes(password) < 8 || bytes(password) > 63)) errors.wifiPassword = T('A WiFi password has 8 to 63 characters.');
    if (ssid) Object.assign(settings, { ssid, password });

    const value = (id) => $(id).value.trim();
    const provider = $('aiService').value;
    const { key: keySetting, also } = SERVICES[provider];
    const aiKey = value('aiKey'), voiceKey = provider === 'openai' ? '' : value('voiceKey');
    const keyError = (text, openai) => {
        if (bytes(text) < 8 || bytes(text) > 300 || /\s/.test(text)) return T('A key has 8 to 300 characters and no spaces.');
        if (openai && text.startsWith('sk-ant-')) return T('This is a key from Anthropic, not from OpenAI.');
        return '';
    };
    if (aiKey) {
        const wrong = keyError(aiKey, provider === 'openai');
        if (wrong) errors.aiKey = wrong;
        Object.assign(settings, { provider, [keySetting]: aiKey });
        for (const id of also) settings[id] = value(id);
        if (also.includes('ikProduct') && !/^\d{1,20}$/.test(value('ikProduct'))) errors.ikProduct = T('Enter the product ID. It\'s a number.');
        if (also.includes('customUrl') && !/^https:\/\/\S+$/.test(value('customUrl'))) errors.customUrl = T('The address must start with https://');
        else if (also.includes('customUrl') && bytes(value('customUrl')) > 200) errors.customUrl = T('That\'s too long: at most 200 characters.');
        if (also.includes('customModel') && !value('customModel')) errors.customModel = T('Enter the model name.');
        else if (also.includes('customModel') && bytes(value('customModel')) > 200) errors.customModel = T('That\'s too long: at most 200 characters.');
    } else if (voiceKey || also.some(value)) {
        errors.aiKey = T('Enter the key for this AI service too.');
    }
    if (voiceKey) {
        const wrong = keyError(voiceKey, true);
        if (wrong) errors.voiceKey = wrong;
        settings.apiKey = voiceKey;
    }
    return { settings, errors };
}

/** Shows what's wrong below the fields. True when nothing is. */
function showFieldErrors(errors) {
    for (const id of FIELDS) {
        $(id + 'Error').textContent = errors[id] || '';
        $(id + 'Error').classList.toggle('hidden', !errors[id]);
        $(id).setAttribute('aria-invalid', String(!!errors[id]));
    }
    const first = FIELDS.map($).filter(el => errors[el.id])
        .sort((a, b) => a.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING ? -1 : 1)[0];
    if (first) first.focus();
    return !first;
}

function showService() {
    const service = $('aiService').value;
    document.querySelectorAll('[data-service]').forEach(el =>
        el.classList.toggle('hidden', !el.dataset.service.split(' ').includes(service)));
    showFieldErrors({});
}

function showSecrets() {
    SECRETS.forEach(id => { $(id).type = $('showSecrets').checked ? 'text' : 'password'; });
}

/** What the last install should put on the stick, until it's there: for "Send my settings". In memory only. */
let pending = null;
let pendingVendor = null;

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

/** Once the key is on the stick: gone from the tab, later installs send nothing. */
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

/** Once the settings are on the stick: gone from the page. */
function forgetSettings() {
    if (pending && pending.apiKey && pending.apiKey === key) forgetKey();
    pending = null;
    FIELDS.forEach(id => { $(id).value = ''; });
    $('showSecrets').checked = false;
    showSecrets();
}

/** What the Done state says about the settings. The firmware's OK means stored, not that the WiFi has let it in. */
function settingsOutcome(result) {
    const sent = result === 'ok';
    const refused = result.startsWith('fail');
    let text;
    if (refused) {
        text = T('Zitro is on your stick, but it didn\'t accept your settings. Join the WiFi called "zitro" with your phone or computer and open zitro.local to enter them there.');
    } else if (!sent) {
        text = T('Zitro is on your stick, but your settings haven\'t arrived yet. Wait until the Zitro logo shows (screen still dark? press the power button once), then click "Send my settings".');
    } else if (!pending.ssid) {
        text = T('Your AI key is on the stick too. Now connect Zitro to your WiFi: join the WiFi called "zitro" with your phone or computer and open zitro.local.');
    } else {
        text = (pending.provider ? T('Your WiFi and your AI key are on the stick too.') : T('Your WiFi is on the stick too.')) + ' '
            + T('If your stick opens a WiFi called "zitro", something is still missing or the WiFi password is wrong: join it with your phone and open zitro.local.');
    }
    if (sent) forgetSettings();
    $('settingsResult').textContent = text;
    $('settingsResult').classList.toggle('install-hint', !sent);
    $('settingsResult').classList.remove('hidden');
    $('settingsBtn').textContent = T('Send my settings');
    $('settingsBtn').classList.toggle('hidden', sent || refused);
    $('doneNew').classList.add('hidden');
}

async function resendSettings() {
    if (working || !pending) return;
    const ports = (await navigator.serial.getPorts()).filter(p => p.getInfo().usbVendorId === pendingVendor);
    let port = ports.length === 1 ? ports[0] : null;
    if (!port) {
        try {
            port = await navigator.serial.requestPort({ filters: [{ usbVendorId: pendingVendor }] });
        } catch (e) {
            return;
        }
    }
    working = true;
    $('settingsBtn').disabled = true;
    $('settingsResult').textContent = T('Sending your settings…');
    try {
        const result = await sendSettingsOnly({ port, settings: pending });
        log(`Settings: ${result}`);
        settingsOutcome(result);
    } catch (error) {
        log(String(error && error.message || error));
        settingsOutcome('no-answer');
    } finally {
        working = false;
        $('settingsBtn').disabled = false;
    }
}

function log(line) {
    $('installLog').textContent += line + '\n';
}

async function start() {
    if (working) return;
    const { settings: typed, errors } = typedSettings();
    if (Object.keys(errors).length) {
        show('Ready');  // Also from "Try again"
        showFieldErrors(errors);
        return;
    }
    showFieldErrors({});
    // A typed key wins over the link's. With another AI service, the link's OpenAI key is there for the voice
    const settings = { ...(useKey() ? { provider: 'openai', apiKey: key } : {}), ...typed };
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
    $('settingsResult').classList.add('hidden');
    $('settingsBtn').classList.add('hidden');
    $('doneNew').classList.remove('hidden');
    pending = Object.keys(settings).length ? settings : null;
    pendingVendor = port.getInfo().usbVendorId;
    show('Working');
    const stick = stickFor(port);
    try {
        if (!stick) throw new InstallError('wrong-board');
        progress(T('Getting Zitro…'), null);
        const { firmware, images } = await loadPackage(stick, new URL(FIRMWARE, location.href));
        log(`${stick.name}, Zitro ${firmware}`);
        const { running, settings: outcome } = await install({
            port, stick, images, log,
            settings: pending,
            onStep: (step) => {
                if (step === 'connecting') progress(T('Connecting to the stick…'), null);
                if (step === 'writing') progress(T('Writing Zitro…'), 0);
                if (step === 'restarting') progress(T('Starting Zitro…'), 1);
                if (step === 'settings') progress(T('Sending your settings…'), 1);
            },
            onProgress: (share) => progress(T('Writing Zitro…'), share)
        });
        // Not heard from Zitro after the restart: point to the power button
        $('notStarted').classList.toggle('install-hint', !running);
        if (outcome) settingsOutcome(outcome);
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
    $('settingsBtn').addEventListener('click', resendSettings);
    $('aiService').addEventListener('change', showService);
    $('showSecrets').addEventListener('change', showSecrets);
    // A browser may bring back what was chosen before a reload
    showService();
    showSecrets();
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
