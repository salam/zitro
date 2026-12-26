// The installer page's flasher (webpage2/flasher.js, with the real esptool-js) against simulated sticks.
import assert from 'node:assert/strict';
import { createHash, randomBytes } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { inflateSync } from 'node:zlib';
import { InstallError, install, loadPackage, md5, sendSettingsOnly, stickFor } from '../../webpage2/flasher.js';
import { makePackage } from './fake_package.mjs';
import { FakeStick } from './fake_stick.mjs';
import { runTests } from './run_tests.mjs';

const nodeMd5 = (data) => createHash('md5').update(data).digest('hex');
const sha256 = (data) => createHash('sha256').update(data).digest('hex');
const BASE = 'https://zitro.test/downloads/firmware/test/';
const serve = ({ manifest, files }) => async (url) => {
    const path = String(url).slice(BASE.length);
    const body = path.endsWith('manifest.json') ? Buffer.from(JSON.stringify(manifest)) : files[path];
    return body ? new Response(body) : new Response('', { status: 404 });
};

const fails = (promise, code) => assert.rejects(promise, (e) => {
    assert.ok(e instanceof InstallError, `an InstallError, not ${e.stack}`);
    assert.equal(e.code, code, e.message);
    return true;
});

async function setUp(chip, options = {}) {
    const pack = makePackage(chip);
    const port = new FakeStick({ chip, inflate: (d) => new Uint8Array(inflateSync(d)), md5: nodeMd5, ...options });
    const stick = stickFor(port);
    const { images } = await loadPackage(stick, BASE, serve(pack));
    const before = port.flash.slice();
    const steps = [], progress = [], lines = [];
    const run = (more = {}) => install({ port, stick, images, onStep: s => steps.push(s), onProgress: p => progress.push(p),
        log: l => lines.push(l), ...more });
    return { pack, port, images, before, steps, progress, lines, run };
}

function assertInstalled({ port, images, before, pack }) {
    const expected = before.slice();
    for (const { data, address } of images) expected.set(data, address);
    assert.ok(Buffer.from(port.flash).equals(Buffer.from(expected)), 'the flash holds the package and nothing else changed');
    assert.ok(port.flash.slice(0x9000, 0xe000).every(b => b === 0x4e), 'the settings stay');
    assert.equal(images.length, 4 + pack.manifest.wipes.length);
    assert.equal(port.state, 'firmware', 'the stick runs its firmware');
    assert.equal(port.restarts, 1);
    assert.equal(port.readable, null, 'the port is closed');
}

const untouched = (s) => assert.ok(Buffer.from(s.port.flash).equals(Buffer.from(s.before)), 'nothing was written');

const SETTINGS = { ssid: 'Zürich "5" \\ Büro', password: ' pass wört ', provider: 'anthropic',
    claudeKey: 'sk-ant-' + 'c'.repeat(90), apiKey: 'sk-proj-' + 'v'.repeat(150) };
const noSecrets = (s) => assert.ok(!s.lines.some(l => ['ssid', 'password', 'claudeKey', 'apiKey'].some(k => l.includes(SETTINGS[k]))),
    'no value is logged');

const tests = {
    'the library is the published one': () => {
        const file = readFileSync(new URL('../../webpage2/vendor/esptool-js-0.7.1/esptool.js', import.meta.url));
        assert.equal(sha256(file), 'd6a4b0b7c9b747a7370cfa976164a962f56332d5faa7c3b45cdb95a2a8b1d456');
    },
    'md5 agrees with Node': () => {
        for (const n of [0, 1, 55, 56, 63, 64, 65, 119, 120, 1000, 300001]) {
            const data = new Uint8Array(randomBytes(n));
            assert.equal(md5(data), nodeMd5(data), `${n} bytes`);
        }
    },
    'only the two sticks are known': () => {
        const of = (vendor) => stickFor({ getInfo: () => ({ usbVendorId: vendor }) });
        assert.equal(of(0x1a86).board, 'plus2');
        assert.equal(of(0x303a).board, 'sticks3');
        assert.equal(of(0x0403), null);
        assert.equal(of(undefined), null);
    },

    'PLUS2: installs': async () => {
        const s = await setUp('plus2');
        await s.run();
        assertInstalled(s);
        assert.deepEqual(s.port.opened, [115200, 460800]);
        assert.deepEqual(s.steps, ['connecting', 'writing', 'restarting']);
        assert.ok(s.progress.every((p, i) => p >= 0 && p <= 1 && (!i || p >= s.progress[i - 1])), 'progress only grows');
        assert.equal(s.progress.at(-1), 1);
        assert.ok(!s.port.ops.includes(0xd0), 'the flash is never erased as a whole');
    },
    'StickS3: installs, watchdogs off, no change of speed': async () => {
        const s = await setUp('sticks3');
        assert.deepEqual(await s.run(), { running: true });
        assertInstalled(s);
        assert.deepEqual(s.port.opened, [115200]);
        assert.ok(s.port.blocks > 3, 'the write is long enough for the watchdog to matter');
    },
    'StickS3: a port that goes away in the restart is fine': async () => {
        const s = await setUp('sticks3', { vanishOnRestart: true });
        assert.deepEqual(await s.run({ bootLimit: 3000 }), { running: false });
        for (const { data, address } of s.images) {
            assert.ok(Buffer.from(s.port.flash.slice(address, address + data.length)).equals(Buffer.from(data)));
        }
    },
    'StickS3 with firmware that shows another USB product still gets the USB reset': async () => {
        const s = await setUp('sticks3', { product: 0x832b });
        await s.run();
        assertInstalled(s);
    },
    'StickS3 put into download mode by hand: Zitro really starts': async () => {
        const s = await setUp('sticks3', { manualLoader: true });
        assert.deepEqual(await s.run(), { running: true });
        assertInstalled(s);
    },
    'StickS3: says so when Zitro does not answer after the restart': async () => {
        const s = await setUp('sticks3', { mute: true });
        assert.deepEqual(await s.run({ bootLimit: 1500 }), { running: false });
        assertInstalled(s);
    },
    'StickS3: the key from the link reaches the running firmware': async () => {
        const s = await setUp('sticks3');
        const settings = { provider: 'openai', apiKey: 'sk-test-' + 'x'.repeat(40) };
        assert.deepEqual(await s.run({ settings }), { running: true, settings: 'ok' });
        assertInstalled(s);
        assert.deepEqual(s.port.provisioned, settings);
        assert.ok(!s.lines.some(l => l.includes(settings.apiKey)), 'the key is never logged');
    },
    'StickS3: the key arrives even when the restart takes the port along': async () => {
        const s = await setUp('sticks3', { vanishOnProvision: true });
        const settings = { provider: 'openai', apiKey: 'sk-test-' + 'y'.repeat(40) };
        assert.deepEqual(await s.run({ settings }), { running: true, settings: 'ok' });
        assert.deepEqual(s.port.provisioned, settings);
    },
    'StickS3: a key the firmware refuses is reported, nothing stored': async () => {
        const s = await setUp('sticks3');
        assert.deepEqual(await s.run({ settings: { provider: 'openai', apiKey: 'short' } }), { running: true, settings: 'fail key' });
        assert.equal(s.port.provisioned, undefined);
    },
    'StickS3: no answer to the settings is not a failed install': async () => {
        const s = await setUp('sticks3', { silentProvision: true });
        assert.deepEqual(await s.run({ settings: { provider: 'openai', apiKey: 'sk-test-' + 'z'.repeat(40) } }), { running: true, settings: 'no-answer' });
        assertInstalled(s);
    },
    'StickS3: Zitro silent after the restart, so the key is not sent': async () => {
        const s = await setUp('sticks3', { mute: true });
        assert.deepEqual(await s.run({ bootLimit: 1500, settings: { provider: 'openai', apiKey: 'sk-test-' + 'z'.repeat(40) } }),
            { running: false, settings: 'not-sent' });
    },
    'StickS3: the key alone reaches a stick that already runs Zitro': async () => {
        const port = new FakeStick({ chip: 'sticks3', vanishOnProvision: true });
        const settings = { provider: 'openai', apiKey: 'sk-test-' + 'w'.repeat(40) };
        assert.equal(await sendSettingsOnly({ port, settings }), 'ok');
        assert.deepEqual(port.provisioned, settings);
        assert.equal(port.readable, null, 'the port is closed');
    },
    'StickS3: the key alone waits for Zitro and gives up when it stays silent': async () => {
        const port = new FakeStick({ chip: 'sticks3', mute: true });
        assert.equal(await sendSettingsOnly({ port, settings: { apiKey: 'sk-test-' + 'w'.repeat(40) }, bootLimit: 1500 }), 'not-running');
        assert.equal(port.provisioned, undefined);
        assert.equal(port.readable, null, 'the port is closed');
    },
    'StickS3: WiFi and key arrive together, umlauts included': async () => {
        const s = await setUp('sticks3');
        assert.deepEqual(await s.run({ settings: SETTINGS }), { running: true, settings: 'ok' });
        assert.deepEqual(s.port.provisioned, SETTINGS);
        assert.equal(s.steps.at(-1), 'settings');
        noSecrets(s);
    },
    'PLUS2: the settings arrive after the port opens again at the firmware\'s speed': async () => {
        const s = await setUp('plus2');
        assert.deepEqual(await s.run({ settings: SETTINGS }), { running: true, settings: 'ok' });
        assertInstalled(s);
        assert.deepEqual(s.port.opened, [115200, 460800, 115200]);
        assert.deepEqual(s.port.provisioned, SETTINGS);
        noSecrets(s);
    },
    'PLUS2: noise on the line while it starts does not stop the settings': async () => {
        const s = await setUp('plus2', { noiseOnReopen: true });
        assert.deepEqual(await s.run({ settings: SETTINGS }), { running: true, settings: 'ok' });
        assert.deepEqual(s.port.provisioned, SETTINGS);
        assert.equal(s.port.readable, null, 'the port is closed');
    },
    'PLUS2: unplugged after the install ends the wait at once': async () => {
        const s = await setUp('plus2', { mute: true });
        const start = Date.now();
        const run = s.run({ settings: SETTINGS, onStep: step => { if (step === 'settings') setTimeout(() => s.port.unplug(), 300); } });
        assert.deepEqual(await run, { running: true, settings: 'not-sent' });
        assert.ok(Date.now() - start < 10000, 'not the whole minute');
    },
    'PLUS2: the settings arrive after the slow second try too': async () => {
        const s = await setUp('plus2', { slowOnly: true });
        assert.deepEqual(await s.run({ settings: SETTINGS }), { running: true, settings: 'ok' });
        assert.deepEqual(s.port.provisioned, SETTINGS);
    },
    'PLUS2: settings that do not get through never fail the install': async () => {
        for (const [options, outcome] of [[{ mute: true }, 'not-sent'], [{ reopenFails: true }, 'not-sent'],
            [{ silentProvision: true }, 'no-answer']]) {
            const s = await setUp('plus2', options);
            assert.deepEqual(await s.run({ settings: SETTINGS, settingsLimit: 1500 }), { running: true, settings: outcome });
            assertInstalled(s);
            assert.equal(s.port.provisioned, undefined);
        }
    },
    'PLUS2: falls back to the slow speed': async () => {
        const s = await setUp('plus2', { slowOnly: true });
        await s.run();
        assertInstalled(s);
        assert.equal(s.port.opened.at(-1), 115200);
    },
    'PLUS2: a bad write is noticed and written again': async () => {
        const s = await setUp('plus2', { badWrites: 1 });
        await s.run();
        assertInstalled(s);
        assert.ok(s.lines.some(l => l.startsWith('verify-failed')));
    },
    'a write that stays bad is never reported as done': async () => {
        await fails((await setUp('plus2', { badWrites: 99 })).run(), 'verify-failed');
        await fails((await setUp('sticks3', { badWrites: 99 })).run(), 'verify-failed');
    },
    'the wrong chip is refused, nothing written': async () => {
        for (const [chip, options] of [['sticks3', { imageId: 5 }], ['plus2', { actual: 'sticks3' }],
            ['plus2', { magic: 0x1b31506f }], ['plus2', { magic: 0x12345678 }]]) {
            const s = await setUp(chip, options);
            await fails(s.run(), 'wrong-board');
            untouched(s);
            assert.equal(s.port.state, 'firmware', 'it runs its own firmware again');
        }
    },
    'too little flash is refused, nothing written': async () => {
        for (const flashBits of [22, 0, 0xff]) {
            const s = await setUp('plus2', { flashBits });
            await fails(s.run(), 'wrong-board');
            untouched(s);
        }
    },
    'a port that does not open': async () => {
        const s = await setUp('plus2', { openFails: true });
        await fails(s.run(), 'port-open');
        untouched(s);
    },
    'a stick that does not answer': async () => {
        const s = await setUp('sticks3', { neverInLoader: true });
        await fails(s.run(), 'no-answer');
        untouched(s);
        assert.equal(s.port.readable, null, 'the port is free for the next try');
    },
    'a device that takes no data ends after the limit': async () => {
        // UiFlow2 on a new StickS3 is like this: the page then explains download mode
        for (const [chip, code] of [['sticks3', 'no-answer'], ['plus2', 'stalled']]) {
            const s = await setUp(chip, { deaf: true });
            await fails(s.run({ connectLimit: 1000 }), code);
            untouched(s);
        }
    },
    'unplugged in the middle': async () => {
        const s = await setUp('plus2', { unplugAfter: 8 });
        const start = Date.now();
        await fails(s.run(), 'unplugged');
        assert.ok(Date.now() - start < 8000, 'says so soon');
    },

    'a damaged or foreign package is refused': async () => {
        const stick = stickFor({ getInfo: () => ({ usbVendorId: 0x1a86 }) });
        const refuse = async (change, code = 'firmware-damaged') => {
            const pack = makePackage('plus2');
            change(pack);
            await fails(loadPackage(stick, BASE, serve(pack)), code);
        };
        const rehash = (pack, i) => {
            const part = pack.manifest.parts[i];
            part.size = pack.files[`plus2/${part.file}`].length;
            part.sha256 = sha256(pack.files[`plus2/${part.file}`]);
        };
        await refuse(p => { p.files['plus2/application.bin'][5000] ^= 1; });
        await refuse(p => { p.files['plus2/application.bin'] = p.files['plus2/application.bin'].slice(0, 1000); });
        await refuse(p => { p.files['plus2/application.bin'][12] = 9; rehash(p, 3); });  // The StickS3's app
        await refuse(p => { p.files['plus2/bootloader.bin'][0] = 0; rehash(p, 0); });
        await refuse(p => { p.manifest.chip = 'esp32s3'; });
        await refuse(p => { p.manifest.parts = []; });
        await refuse(p => { p.manifest.parts[3].file = '../sticks3/application.bin'; });
        await refuse(p => { p.manifest.wipes[0].offset = 0x9000; });   // The settings
        await refuse(p => { p.manifest.wipes[0].offset = 0x20000; });  // Inside the app
        await refuse(p => { p.manifest.wipes[0].offset = 0x7ff800; });
        await refuse(p => { p.manifest.wipes[0].offset = 0x800000; });
        await refuse(p => { delete p.files['plus2/application.bin']; }, 'download-failed');
    }
};

// esptool-js reports every closed port on the console
const say = console.log;
console.log = () => {};
const failed = await runTests(tests, process.argv[2], say);
say(failed ? `${failed} failed` : 'web installer: all tests passed');
process.exit(failed ? 1 : 0);
