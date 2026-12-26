// Puts Zitro on a stick from the browser (install.html), over Web Serial. No page code in here: install.js shows
// what happens, tests/web-installer runs this file against a simulated stick.
//
// Same order and same checks as the Mac app's flasher (installer/native_flasher). Espressif's esptool-js speaks
// the protocol; what it leaves out on these two chips is done here:
//   - the StickS3's watchdogs, which nothing feeds over its own USB: they would reset the chip mid-write
//   - the flash size, without which the stub refuses addresses above its default size
//   - a checksum, without which the library doesn't verify what it wrote
//   - a full reset pulse at the end: the library's own only lets go of the line. A StickS3 put into download mode
//     by hand stays there after that pulse and needs its watchdog's reset
import { ESPLoader, Transport } from './vendor/esptool-js-0.7.1/esptool.js';

export const PLUS2_VENDOR = 0x1a86;  // WCH USB serial chip: the M5StickC Plus2
export const S3_VENDOR = 0x303a;     // Espressif: the ESP32-S3's own USB, the StickS3

const STICKS = {
    [PLUS2_VENDOR]: { board: 'plus2', name: 'M5StickC PLUS2', chip: 'esp32', chipName: 'ESP32', imageId: 0, bootloader: 0x1000 },
    [S3_VENDOR]: { board: 'sticks3', name: 'M5Stack StickS3', chip: 'esp32s3', chipName: 'ESP32-S3', imageId: 9, bootloader: 0x0 }
};

const ROM_BAUD = 115200;
const FAST_BAUD = 460800;            // 921600 loses data on the Plus2
const APP_OFFSET = 0x10000;
const SETTINGS = [0x9000, 0xe000];   // Keys and WiFi networks: never written
const MIN_FLASH = 8 * 1024 * 1024;

const SPI_SET_PARAMS = 0x0b;
// ESP32-S3 registers (esptool v4.7.0, targets/esp32s3.py)
const S3_UART_NUMBER = 0x3fcef14c;
const S3_USB_OTG = 3;
const S3_USB_JTAG = 4;
const S3_WDT_CONFIG0 = 0x60008098;
const S3_WDT_CONFIG1 = 0x6000809c;
const S3_WDT_PROTECT = 0x600080b0;
const S3_WDT_KEY = 0x50d83aa1;
const S3_SWD_CONFIG = 0x600080b4;
const S3_SWD_AUTO_FEED = 0x80000000;
const S3_SWD_PROTECT = 0x600080b8;
const S3_SWD_KEY = 0x8f1d312a;
const S3_STRAP = 0x60004038;          // The boot pins as read at the last full reset
const S3_STRAP_NORMAL_BOOT = 0x8;
const S3_OPTION1 = 0x6000812c;
const S3_FORCE_DOWNLOAD = 0x1;

/** A failure the page explains in plain words. `code` is stable, install.js switches on it. */
export class InstallError extends Error {
    constructor(code, detail = '') {
        super(detail ? `${code}: ${detail}` : code);
        this.name = 'InstallError';
        this.code = code;
    }
}

const sleep = (ms) => new Promise(resolve => setTimeout(resolve, ms));

/** Which stick sits behind a port the visitor chose, null for anything else. */
export function stickFor(port) {
    return STICKS[port.getInfo().usbVendorId] || null;
}

// ---------- Firmware package ----------

const hex = (bytes) => Array.from(bytes, b => b.toString(16).padStart(2, '0')).join('');

/**
 * Downloads the stick's firmware package and refuses it if anything doesn't match its manifest. Runs before the
 * stick is touched. `base` is the folder that holds plus2/ and sticks3/.
 */
export async function loadPackage(stick, base, fetchFile = (url) => fetch(url)) {
    const damaged = (detail) => new InstallError('firmware-damaged', detail);
    const get = async (file) => {
        let response;
        try {
            response = await fetchFile(new URL(`${stick.board}/${file}`, base));
            if (!response.ok) throw new Error(String(response.status));
            return await response.arrayBuffer();
        } catch (e) {
            throw new InstallError('download-failed', `${file} ${e.message}`);
        }
    };

    let manifest;
    const raw = await get('manifest.json');
    try {
        manifest = JSON.parse(new TextDecoder().decode(raw));
    } catch (e) {
        throw damaged('manifest.json');
    }
    if (!manifest || manifest.chip !== stick.chip || !Array.isArray(manifest.parts) || !manifest.parts.length) {
        throw damaged('manifest for another stick');
    }

    const images = [];
    for (const part of manifest.parts) {
        if (!/^[a-z0-9_]+\.bin$/.test(part.file)) throw damaged(String(part.file));
        const data = new Uint8Array(await get(part.file));
        const hash = hex(new Uint8Array(await crypto.subtle.digest('SHA-256', data)));
        if (data.length !== part.size || hash !== part.sha256) throw damaged(part.file);
        images.push({ name: part.name, address: part.offset, data });
    }

    // The bootloader and the app must be built for this chip and sit where it looks for them
    for (const address of [stick.bootloader, APP_OFFSET]) {
        const image = images.find(i => i.address === address);
        if (!image || image.data[0] !== 0xe9 || (image.data[12] | image.data[13] << 8) !== stick.imageId) {
            throw damaged(`no ${stick.chipName} image at 0x${address.toString(16)}`);
        }
    }
    for (const wipe of manifest.wipes || []) {
        images.push({ name: wipe.name, address: wipe.offset, data: new Uint8Array(wipe.size).fill(0xff) });
    }

    // Nothing may overlap, run off the flash, or reach the stored settings. The flash is erased in 4 KB sectors
    const sorted = [...images].sort((a, b) => a.address - b.address);
    sorted.forEach((image, i) => {
        const end = image.address + Math.ceil(image.data.length / 4096) * 4096;
        const next = sorted[i + 1];
        if (!Number.isInteger(image.address) || image.address < 0 || image.address % 4096 || !image.data.length
            || end > MIN_FLASH || (next && end > next.address) || (image.address < SETTINGS[1] && end > SETTINGS[0])) {
            throw damaged(`${image.name} is in the wrong place`);
        }
    });
    return { firmware: String(manifest.firmware), images };
}

// ---------- Install ----------

/**
 * Writes the package to the stick behind `port` and starts Zitro. Throws an InstallError.
 * onStep('connecting' | 'writing' | 'restarting' | 'settings'), onProgress(0..1), log(line): what happens, for the page.
 * Returns { running }: whether Zitro answered after the restart. Asked of the StickS3 only, which can get stuck in
 * its loader; true for the PLUS2, which can't and is only asked when it gets settings.
 * `settings` (optional, e.g. { ssid, password, provider, apiKey }): sent once Zitro answers, with the firmware's
 * `provision` command (docs/CONFIG_HANDOVER.md). Then the result also has `settings`: 'ok', 'fail <kind>',
 * 'no-answer' or 'not-sent' (Zitro didn't answer). They never make a finished install fail. No value is ever logged.
 */
export async function install({ port, stick, images, onStep = () => {}, onProgress = () => {}, log = () => {},
                                idleLimit = 45000, connectLimit = 15000, bootLimit = 20000, settingsLimit = 60000, settings = null }) {
    // The StickS3's own USB has no baud rate: a slower second try would be the same try
    const bauds = stick.board === 'sticks3' ? [ROM_BAUD] : [FAST_BAUD, ROM_BAUD];
    for (let i = 0; i < bauds.length; i++) {
        try {
            const result = await attempt({ port, stick, images, baud: bauds[i], onStep, onProgress, log, idleLimit, connectLimit, bootLimit, settings });
            // The PLUS2's port still runs at the flasher's speed: it opens anew at the firmware's
            if (settings && stick.board === 'plus2') {
                onStep('settings');
                result.settings = await sendSettingsOnly({ port, settings, bootLimit: settingsLimit }).catch(() => 'not-sent');
                if (result.settings === 'not-running') result.settings = 'not-sent';
                log(`Settings: ${result.settings}`);
            }
            if (settings && !result.settings) result.settings = 'not-sent';
            return result;
        } catch (error) {
            log(`${error.message}`);
            const again = ['no-answer', 'verify-failed', 'transfer-failed'].includes(error.code);
            if (!again || i + 1 === bauds.length) throw error;
            log(`Trying again at ${bauds[i + 1]} baud`);
        }
    }
}

async function attempt({ port, stick, images, baud, onStep, onProgress, log, idleLimit, connectLimit, bootLimit, settings }) {
    let phase = 'connecting';
    let unplugged = false;
    let abandoned = false;
    let running = false;
    let sent;
    let lastSign = Date.now();
    const sign = () => { lastSign = Date.now(); };

    const transport = new Transport(port, false);
    const openPort = transport.connect.bind(transport);
    transport.connect = async (...args) => {
        try {
            await openPort(...args);
        } catch (e) {
            throw new InstallError('port-open', e.message);
        }
    };
    // Once given up on, nothing more may reach the stick from a call that's still hanging
    for (const name of ['read', 'write']) {
        const original = transport[name].bind(transport);
        transport[name] = async (...args) => {
            if (abandoned) throw new InstallError('stalled');
            return original(...args);
        };
    }
    const loader = new ESPLoader({
        transport,
        baudrate: baud,
        romBaudrate: ROM_BAUD,
        terminal: {
            clean() {},
            write(text) { this.writeLine(text); },
            writeLine(text) { sign(); if (text.trim()) log(text.trim()); }
        }
    });

    const onUnplugged = () => { unplugged = true; };
    port.addEventListener?.('disconnect', onUnplugged);

    // A device that takes no data makes a write wait forever: give up after a while without any sign of life
    let watch;
    const silence = new Promise((resolve, reject) => {
        watch = setInterval(() => {
            // Handing over settings, the StickS3 restarts and may take its port along: sendSettings sees to that
            if (unplugged && phase !== 'settings') reject(new InstallError('unplugged'));
            else if (Date.now() - lastSign > (phase === 'connecting' ? connectLimit : idleLimit)) reject(new InstallError('stalled'));
        }, 250);
    });

    const work = async () => {
        onStep('connecting');
        await connect(loader, stick, log);
        sign();
        if (baud !== ROM_BAUD) await loader.changeBaud();
        await setFlashSize(loader);

        phase = 'writing';
        onStep('writing');
        const total = images.reduce((sum, image) => sum + image.data.length, 0);
        const before = images.map((_, i) => images.slice(0, i).reduce((sum, image) => sum + image.data.length, 0));
        await loader.writeFlash({
            fileArray: images.map(({ data, address }) => ({ data, address })),
            flashSize: 'keep', flashMode: 'keep', flashFreq: 'keep',  // As built: the bootloader is written unchanged
            eraseAll: false,  // The settings stay
            compress: true,
            calculateMD5Hash: md5,
            reportProgress: (i, written, size) => {
                sign();
                onProgress((before[i] + images[i].data.length * written / size) / total);
            }
        });

        phase = 'restarting';
        onStep('restarting');
        await restart(loader, stick).catch(e => log(`Restart: ${e.message}`));
        running = stick.board !== 'sticks3' || await isRunning(port, transport, bootLimit, () => unplugged || abandoned);
        log(running ? 'Zitro is running' : 'No answer from Zitro after the restart');
        if (settings && running && stick.board === 'sticks3') {
            phase = 'settings';
            onStep('settings');
            sign();
            sent = await sendSettings(port, transport, settings, () => unplugged || abandoned);
            log(`Settings: ${sent}`);
        }
    };

    try {
        await Promise.race([work(), silence]);
        return sent ? { running, settings: sent } : { running };
    } catch (error) {
        // Not our stick: let it go on with what it was doing
        if (error.code === 'wrong-board' || /Unexpected chip/i.test(error.message)) await pulseReset(transport).catch(() => {});
        abandoned = true;
        // All regions are written and verified: a StickS3 that takes its port along into the restart is fine
        if (phase === 'restarting') return { running };
        if (phase === 'settings') return { running, settings: 'no-answer' };
        // A new StickS3's own firmware (UiFlow2) takes no data: the way out is download mode, as for a silent one
        if (error.code === 'stalled' && phase === 'connecting' && stick.board === 'sticks3') {
            throw new InstallError('no-answer', 'takes no data');
        }
        throw explain(error, { phase, unplugged });
    } finally {
        clearInterval(watch);
        silence.catch(() => {});
        port.removeEventListener?.('disconnect', onUnplugged);
        // The library waits here for as long as a stuck write holds the port
        await Promise.race([transport.disconnect().catch(() => {}), sleep(2000)]);
    }
}

/** Resets the stick into its loader and refuses the wrong board, before anything is written. */
async function connect(loader, stick, log) {
    await loader.detectChip(stick.board === 'sticks3' ? 'usb_reset' : 'default_reset');
    if (loader.chip.CHIP_NAME !== stick.chipName || loader.secureDownloadMode) {
        throw new InstallError('wrong-board', loader.chip.CHIP_NAME);
    }

    let usb = null;
    if (stick.board === 'sticks3') {
        usb = await loader.readReg(S3_UART_NUMBER) & 0xff;
        if (usb === S3_USB_OTG) {
            loader.ESP_RAM_BLOCK = loader.chip.USB_RAM_BLOCK;
        } else if (usb === S3_USB_JTAG) {
            await loader.writeReg(S3_WDT_PROTECT, S3_WDT_KEY);
            await loader.writeReg(S3_WDT_CONFIG0, 0);
            await loader.writeReg(S3_WDT_PROTECT, 0);
            await loader.writeReg(S3_SWD_PROTECT, S3_SWD_KEY);
            await loader.writeReg(S3_SWD_CONFIG, await loader.readReg(S3_SWD_CONFIG) | S3_SWD_AUTO_FEED);
            await loader.writeReg(S3_SWD_PROTECT, 0);
        }
    }

    await loader.runStub();
    if (!loader.IS_STUB) throw new InstallError('transfer-failed', 'the flasher program did not start');
    if (usb === S3_USB_OTG) loader.FLASH_WRITE_SIZE = loader.chip.USB_RAM_BLOCK;

    // Third byte of the flash's ID: log2 of its size
    const capacity = (await loader.readFlashId() >> 16) & 0xff;
    const size = capacity >= 0x10 && capacity <= 0x1f ? 2 ** capacity : 0;
    log(`${loader.chip.CHIP_NAME}, ${size / 1048576} MB flash`);
    if (size < MIN_FLASH) throw new InstallError('wrong-board', `flash ${size}`);
    loader.zitroFlashSize = size;
}

/** Tells the stub how large the flash is. After a change of speed, which can start the stub anew. */
async function setFlashSize(loader) {
    const params = new Uint8Array(24);
    const view = new DataView(params.buffer);
    // ID, total size, block, sector, page, status mask
    [0, loader.zitroFlashSize, 0x10000, 0x1000, 0x100, 0xffff].forEach((value, i) => view.setUint32(i * 4, value, true));
    await loader.checkCommand('set the flash size', SPI_SET_PARAMS, params);
}

/** Starts the firmware. */
async function restart(loader, stick) {
    if (stick.board === 'sticks3') {
        const strap = await loader.readReg(S3_STRAP);
        const forced = await loader.readReg(S3_OPTION1) & S3_FORCE_DOWNLOAD;
        if (!(strap & S3_STRAP_NORMAL_BOOT) && !forced) {
            // Put into download mode by hand: only a reset of the whole system reads the boot pins again. As in
            // esptool's watchdog reset: 2000 slow clock ticks, stage 0 resets the system
            await loader.writeReg(S3_WDT_PROTECT, S3_WDT_KEY);
            await loader.writeReg(S3_WDT_CONFIG1, 2000);
            await loader.writeReg(S3_WDT_CONFIG0, (1 << 31 | 5 << 28 | 1 << 8 | 2) >>> 0);
            await loader.writeReg(S3_WDT_PROTECT, 0).catch(() => {});  // It may be gone already
            return;
        }
        await loader.writeReg(S3_OPTION1, 0, S3_FORCE_DOWNLOAD);
    }
    await pulseReset(loader.transport);
}

/** Asks the firmware until it answers. False when it doesn't in time, or took its port along into the restart. */
async function isRunning(port, transport, limit, isGone) {
    const deadline = Date.now() + limit;
    let seen = '';
    while (Date.now() < deadline && !isGone()) {
        try {
            const writer = port.writable.getWriter();
            // A stick that's still starting may take no data yet: never wait for it longer than the limit
            const sent = writer.write(new TextEncoder().encode('zitro-ping\n'));
            sent.catch(() => {});
            await Promise.race([sent, sleep(1000)]);
            writer.releaseLock();
        } catch (e) {
            return false;
        }
        await sleep(500);
        seen = (seen + new TextDecoder().decode(transport.peek())).slice(-4096);
        transport.flushInput();
        if (seen.includes('@@ZITRO READY')) return true;
    }
    return false;
}

/**
 * Hands settings to the running firmware: one `provision <JSON>` line, answered with `@@PROVISION OK` (then it
 * restarts with them) or `@@PROVISION FAIL <kind>` (nothing stored). Returns 'ok', 'fail <kind>' or 'no-answer'.
 */
async function sendSettings(port, transport, settings, isGone, limit = 10000) {
    transport.flushInput();
    try {
        const writer = port.writable.getWriter();
        const sent = writer.write(new TextEncoder().encode(`provision ${JSON.stringify(settings)}\n`));
        sent.catch(() => {});
        await Promise.race([sent, sleep(2000)]);
        writer.releaseLock();
    } catch (e) {
        return 'no-answer';
    }
    const deadline = Date.now() + limit;
    let seen = '';
    // The answer may come just before the restart takes the port away: read what arrived once more after that
    for (let last = false; !last;) {
        last = Date.now() >= deadline || isGone();
        await sleep(250);
        seen = (seen + new TextDecoder().decode(transport.peek())).slice(-4096);
        transport.flushInput();
        if (seen.includes('@@PROVISION OK')) return 'ok';
        const fail = seen.match(/@@PROVISION FAIL (\w+)/);
        if (fail) return `fail ${fail[1]}`;
    }
    return 'no-answer';
}

/**
 * Settings only, to a stick that already runs Zitro (no install): for when the install's own hand-over didn't get
 * through, e.g. a StickS3 that left USB on its restart from download mode and came back as a new port. Opens the
 * port itself, asks with `zitro-ping` until Zitro answers (bootLimit), then sends `provision`.
 * Returns 'ok', 'fail <kind>', 'no-answer' (to the settings) or 'not-running' (Zitro didn't answer). No value is logged.
 */
export async function sendSettingsOnly({ port, settings, bootLimit = 20000, answerLimit = 10000 }) {
    try {
        await port.open({ baudRate: ROM_BAUD });
    } catch (e) {
        throw new InstallError('port-open', e.message);
    }
    let seen = '', gone = false, closing = false, reader = null;
    const pump = (async () => {
        // Noise on the line while the stick starts ends the stream, and the port goes on with a new one. After an
        // unplug there is none, or still the broken one
        for (let last = null; !closing && port.readable && port.readable !== last;) {
            last = port.readable;
            reader = last.getReader();
            try {
                for (;;) {
                    const { value, done } = await reader.read();
                    if (done) break;
                    seen = (seen + new TextDecoder().decode(value)).slice(-4096);
                }
            } catch (e) { /* What arrived is in seen */ }
            reader.releaseLock();
            await sleep(0);
        }
        gone = true;
    })();
    const send = async (text) => {
        const writer = port.writable.getWriter();
        const sent = writer.write(new TextEncoder().encode(text));
        sent.catch(() => {});
        await Promise.race([sent, sleep(1000)]);
        writer.releaseLock();
    };
    try {
        const ready = Date.now() + bootLimit;
        while (!seen.includes('@@ZITRO READY')) {
            if (Date.now() > ready || gone) return 'not-running';
            await send('zitro-ping\n').catch(() => {});
            await sleep(500);
        }
        seen = '';
        await send(`provision ${JSON.stringify(settings)}\n`);
        const until = Date.now() + answerLimit;
        while (Date.now() < until) {
            await sleep(250);
            if (seen.includes('@@PROVISION OK')) return 'ok';
            const fail = seen.match(/@@PROVISION FAIL (\w+)/);
            if (fail) return `fail ${fail[1]}`;
        }
        return 'no-answer';
    } finally {
        closing = true;
        await reader?.cancel().catch(() => {});
        await pump;
        await port.close().catch(() => {});
    }
}

/** The reset pulse on the port's lines (esptool's HardReset). */
async function pulseReset(transport) {
    await transport.setDTR(false);
    await transport.setRTS(true);
    await sleep(100);
    await transport.setRTS(false);
}

function explain(error, { phase, unplugged }) {
    if (error instanceof InstallError && error.code !== 'unplugged') return error;
    if (unplugged) return new InstallError('unplugged', phase);
    const text = String(error && error.message || error);
    if (/Unexpected chip/i.test(text)) return new InstallError('wrong-board', text);
    if (/MD5/.test(text)) return new InstallError('verify-failed', text);
    return new InstallError(phase === 'connecting' ? 'no-answer' : 'transfer-failed', text);
}

// ---------- MD5 ----------

const MD5_SHIFTS = [7, 12, 17, 22, 5, 9, 14, 20, 4, 11, 16, 23, 6, 10, 15, 21];
const MD5_TABLE = Uint32Array.from({ length: 64 }, (_, i) => Math.floor(Math.abs(Math.sin(i + 1)) * 2 ** 32));

/** MD5 as hex. Only to compare with what the chip computes from its flash: browsers have no MD5 of their own. */
export function md5(data) {
    const length = ((data.length + 8 >> 6) + 1) * 64;
    const padded = new Uint8Array(length);
    padded.set(data);
    padded[data.length] = 0x80;
    const view = new DataView(padded.buffer);
    view.setUint32(length - 8, data.length << 3, true);
    view.setUint32(length - 4, data.length >>> 29, true);
    let a0 = 0x67452301, b0 = 0xefcdab89 | 0, c0 = 0x98badcfe | 0, d0 = 0x10325476;
    const words = new Int32Array(16);
    for (let offset = 0; offset < length; offset += 64) {
        for (let i = 0; i < 16; i++) words[i] = view.getInt32(offset + i * 4, true);
        let a = a0, b = b0, c = c0, d = d0;
        for (let i = 0; i < 64; i++) {
            const round = i >> 4;
            let f, g;
            if (round === 0) { f = b & c | ~b & d; g = i; }
            else if (round === 1) { f = d & b | ~d & c; g = 5 * i + 1 & 15; }
            else if (round === 2) { f = b ^ c ^ d; g = 3 * i + 5 & 15; }
            else { f = c ^ (b | ~d); g = 7 * i & 15; }
            const sum = a + f + MD5_TABLE[i] + words[g] | 0;
            const shift = MD5_SHIFTS[round * 4 + (i & 3)];
            a = d; d = c; c = b;
            b = b + (sum << shift | sum >>> 32 - shift) | 0;
        }
        a0 = a0 + a | 0; b0 = b0 + b | 0; c0 = c0 + c | 0; d0 = d0 + d | 0;
    }
    const out = new DataView(new ArrayBuffer(16));
    [a0, b0, c0, d0].forEach((value, i) => out.setInt32(i * 4, value, true));
    return hex(new Uint8Array(out.buffer));
}
