// A simulated M5StickC Plus2 (ESP32) or StickS3 (ESP32-S3) behind a Web Serial port, as far as the installer page
// can tell: reset lines, ROM loader, stub, flash. Pure JavaScript, so it runs in Node and in a browser page.
// `inflate` (zlib stream to bytes) and `md5` come from the caller. The real sticks' timing isn't simulated.

const CHIPS = {
    plus2: { vendor: 0x1a86, product: 0x55d4, magic: 0x00f01d83, spi: 0x3ff42000, w0: 0x80, id: null },
    sticks3: { vendor: 0x303a, product: 0x1001, magic: 0x9, spi: 0x60002000, w0: 0x58, id: 9 }
};
const FLASH_SIZE = 8 * 1024 * 1024;
const STUB_DEFAULT_SIZE = 4 * 1024 * 1024;  // What the stub assumes until it's told the size
const S3_UART = 0x3fcef14c, S3_WDT_CONFIG0 = 0x60008098, S3_SWD_CONFIG = 0x600080b4;
const S3_STRAP = 0x60004038, S3_WDT_CONFIG1 = 0x6000809c;

/** The firmware's rules (provisioningError in ai_payload.ino): '' or the kind of field that's wrong. Lengths in bytes. */
function provisioningError(fields) {
    const bytes = (v) => new TextEncoder().encode(v).length;
    if (!fields || typeof fields !== 'object' || Array.isArray(fields) || !Object.keys(fields).length) return 'json';
    for (const [key, value] of Object.entries(fields)) {
        if (typeof value !== 'string') return 'json';
        const size = bytes(value);
        if (key === 'provider') {
            if (!['zitro', 'openai', 'anthropic', 'infomaniak', 'custom'].includes(value)) return 'provider';
        } else if (key === 'ssid') {
            if (size < 1 || size > 32) return 'ssid';
        } else if (key === 'password') {
            if (size && (size < 8 || size > 63)) return 'password';
        } else if (['apiKey', 'claudeKey', 'ikKey', 'customKey', 'zitroKey', 'azKey'].includes(key)) {
            if (size < 8 || size > 300 || value.includes(' ')) return 'key';
        } else if (['oaModel', 'claudeModel', 'ikModel', 'ikProduct', 'customUrl', 'customModel'].includes(key)) {
            if (size > 200 || (key === 'customUrl' && value && !value.startsWith('https://'))) return 'text';
        } else {
            return 'unknown';
        }
    }
    return 'password' in fields && !('ssid' in fields) ? 'ssid' : '';
}

export class FakeStick extends EventTarget {
    /**
     * Options: chip ('plus2' | 'sticks3'), inflate, md5, and what goes wrong: vendor/product (another USB device),
     * actual (another chip than the USB vendor suggests), flashBits (log2 of the flash size), openFails, neverInLoader (sleeps or its firmware
     * holds the USB port), deaf (takes no data), slowOnly (loses data above 115200 baud), badWrites (number of
     * writes that flip a byte), unplugAfter (blocks), vanishOnRestart, manualLoader (put into download mode by hand: a
     * StickS3 then comes back there after every reset but the watchdog's), mute (its firmware never answers),
     * noiseOnReopen (a line error after the
     * port opened again), reopenFails (the port
     * doesn't open again after the install), silentProvision (takes settings without an answer), vanishOnProvision (leaves USB on the restart after settings).
     */
    constructor(options) {
        super();
        this.o = { flashBits: 23, badWrites: 0, ...options };
        this.chip = CHIPS[this.o.actual || this.o.chip];
        this.usb = CHIPS[this.o.chip];
        this.flash = new Uint8Array(FLASH_SIZE).fill(0xff);
        this.flash.fill(0x4e, 0x9000, 0xe000);  // Stored settings
        this.regs = new Map();
        this.latched = !!this.o.manualLoader;
        this.state = this.latched ? 'rom' : 'firmware';  // firmware | rom | stub
        this.restarts = 0;        // Starts of the firmware after it was in the loader
        this.ops = [];
        this.opened = [];
        this.blocks = 0;
        this.dtr = this.rts = false;
        this.baud = 115200;       // The chip's side
        this.stubSize = STUB_DEFAULT_SIZE;
        this.readable = this.writable = null;
    }

    getInfo() {
        return { usbVendorId: this.o.vendor ?? this.usb.vendor, usbProductId: this.o.product ?? this.usb.product };
    }

    async open({ baudRate }) {
        if (this.readable) throw new DOMException('The port is already open.', 'InvalidStateError');
        if (this.o.openFails || (this.o.reopenFails && this.restarts)) throw new DOMException('Failed to open serial port.', 'NetworkError');
        this.hostBaud = baudRate;
        this.opened.push(baudRate);
        this.frame = null;
        this.readable = new ReadableStream({ start: (c) => { this.out = c; } });
        if (this.o.noiseOnReopen && this.restarts) {
            // A framing error: the stream breaks, the port offers a new one (Web Serial)
            setTimeout(() => {
                this.out.error(new DOMException('Framing error', 'FramingError'));
                this.readable = new ReadableStream({ start: (c) => { this.out = c; } });
            }, 20);
        }
        this.writable = new WritableStream({
            write: (chunk) => this.o.deaf ? new Promise(() => {}) : this.receive(chunk)
        });
    }

    async close() {
        if (!this.readable) throw new DOMException('The port is already closed.', 'InvalidStateError');
        if (this.readable.locked || this.writable.locked) throw new TypeError('Cannot cancel a locked stream');
        this.readable = this.writable = null;
    }

    async setSignals({ dataTerminalReady, requestToSend }) {
        if (!this.readable) throw new DOMException('The port is closed.', 'InvalidStateError');
        const before = { dtr: this.dtr, rts: this.rts };
        if (dataTerminalReady !== undefined) this.dtr = dataTerminalReady;
        if (requestToSend !== undefined) this.rts = requestToSend;
        if (this.usb === CHIPS.sticks3) {
            // The chip's own USB port: a rising RTS is the reset, DTR at that moment asks for the loader
            if (this.rts && !before.rts) this.askedForLoader = this.dtr;
            if (!this.rts && before.rts) this.boot(this.askedForLoader);
        } else {
            // Two transistors: RTS alone holds the chip in reset, DTR alone pulls IO0 low
            const reset = (s) => s.rts && !s.dtr;
            if (reset(before) && !reset(this)) this.boot(this.dtr);
        }
    }

    boot(loader) {
        const wasInLoader = this.state !== 'firmware';
        this.state = (loader && !this.o.neverInLoader) || this.latched ? 'rom' : 'firmware';
        this.baud = 115200;
        this.stubSize = STUB_DEFAULT_SIZE;
        this.regs.clear();
        if (this.state === 'firmware' && wasInLoader) {
            this.restarts++;
            if (this.o.vanishOnRestart) this.unplug();
        }
    }

    /** The firmware's provision command (provisioning.ino). */
    provision(json) {
        let fields, kind = '';
        try { fields = JSON.parse(json); } catch (e) { kind = 'json'; }
        if (!kind) kind = provisioningError(fields);
        if (kind) return this.out.enqueue(new TextEncoder().encode(`@@PROVISION FAIL ${kind}\r\n`));
        if (this.o.silentProvision) return;
        this.provisioned = fields;
        this.out.enqueue(new TextEncoder().encode('@@PROVISION OK\r\n'));
        // Restarts 200 ms later, like the firmware; the StickS3 may take its port along
        setTimeout(() => { if (this.o.vanishOnProvision) this.unplug(); }, 200);
    }

    unplug() {
        try { this.out.error(new DOMException('The device has been lost.', 'NetworkError')); } catch (e) { /* closed */ }
        this.o.deaf = true;
        this.dispatchEvent(new Event('disconnect'));
    }

    receive(chunk) {
        if (this.hostBaud !== this.baud) return;  // Noise to the chip
        if (this.state === 'firmware') {
            this.text = (this.text || '') + new TextDecoder().decode(chunk);
            let end;
            while ((end = this.text.indexOf('\n')) >= 0) {
                const line = this.text.slice(0, end).trim();
                this.text = this.text.slice(end + 1);
                if (this.o.mute) continue;
                if (line === 'zitro-ping') this.out.enqueue(new TextEncoder().encode('some boot log\r\n@@ZITRO READY\r\n'));
                if (line.startsWith('provision ')) this.provision(line.slice(10));
            }
            return;
        }
        for (const byte of chunk) {
            if (byte === 0xc0) {
                const frame = this.frame;
                this.frame = frame && frame.length ? null : [];
                if (frame && frame.length) this.command(new Uint8Array(frame));
            } else if (!this.frame) {
                continue;
            } else if (this.escaped) {
                this.frame.push(byte === 0xdc ? 0xc0 : 0xdb);
                this.escaped = false;
            } else if (byte === 0xdb) {
                this.escaped = true;
            } else {
                this.frame.push(byte);
            }
        }
    }

    send(bytes) {
        const out = [0xc0];
        for (const b of bytes) b === 0xc0 ? out.push(0xdb, 0xdc) : b === 0xdb ? out.push(0xdb, 0xdd) : out.push(b);
        out.push(0xc0);
        try { this.out.enqueue(new Uint8Array(out)); } catch (e) { /* closed */ }
    }

    reply(op, { value = 0, data = [], error = 0 } = {}) {
        const status = this.state === 'stub' ? [error ? 1 : 0, error] : [error ? 1 : 0, error, 0, 0];
        const size = data.length + status.length;
        this.send([1, op, size & 0xff, size >> 8, value & 0xff, value >> 8 & 0xff, value >> 16 & 0xff, value >>> 24,
            ...data, ...status]);
    }

    /** Nobody feeds the StickS3's watchdogs over its own USB: they end a longer write unless switched off */
    watchdogBites() {
        return this.chip.id === 9 && this.blocks > 3
            && !(this.regs.get(S3_WDT_CONFIG0) === 0 && this.regs.get(S3_SWD_CONFIG) >>> 31);
    }

    command(frame) {
        const op = frame[1];
        const data = frame.slice(8);
        const view = new DataView(data.buffer);
        const u32 = (i) => view.getUint32(i * 4, true);
        this.ops.push(op);
        switch (op) {
        case 0x08:  // Sync
            for (let i = 0; i < 8; i++) this.reply(op, { value: 0x07071220 });
            break;
        case 0x14:  // Security info: the ESP32 doesn't know it and says so, 8 times over
            if (this.chip.id === null) {
                for (let i = 0; i < 8; i++) this.reply(0xff, { data: [], error: 5 });
            } else {
                this.reply(op, { data: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, this.o.imageId ?? this.chip.id, 0, 0, 0, 0, 0, 0, 0] });
            }
            break;
        case 0x0a: {  // Read register
            const address = u32(0);
            const value = address === 0x40001000 ? this.o.magic ?? this.chip.magic
                : address === S3_UART && this.chip.id === 9 ? 0xab04
                : address === S3_STRAP ? (this.latched ? 0x3 : 0xb) : this.regs.get(address) ?? 0;
            this.reply(op, { value });
            break;
        }
        case 0x09: {  // Write register; the flash's ID appears when the SPI command starts
            let value = u32(1);
            if (u32(0) === this.chip.spi) {
                this.regs.set(this.chip.spi + this.chip.w0, this.o.flashBits << 16 | 0x4020);
                value = 0;
            }
            this.regs.set(u32(0), value);
            this.reply(op);
            // The RTC watchdog, armed to reset the whole system: the boot pins are read anew
            if (u32(0) === S3_WDT_CONFIG0 && value >>> 31 && this.regs.get(S3_WDT_CONFIG1)) {
                setTimeout(() => { this.latched = false; this.boot(false); }, 30);
            }
            break;
        }
        case 0x06:  // Start the stub
            this.reply(op);
            this.state = 'stub';
            this.send([0x4f, 0x48, 0x41, 0x49]);
            break;
        case 0x0b:
            this.stubSize = u32(1);
            this.reply(op);
            break;
        case 0x0f:
            this.reply(op);
            this.baud = this.o.slowOnly ? -1 : u32(0);
            break;
        case 0x10: {
            const [size, , , offset] = [0, 1, 2, 3].map(u32);
            if (offset + size > this.stubSize) { this.reply(op, { error: 6 }); break; }
            this.region = { offset, size, packed: [] };
            this.reply(op);
            break;
        }
        case 0x11: {
            this.blocks++;
            if (this.blocks === this.o.unplugAfter) { this.unplug(); break; }
            if (this.watchdogBites()) { this.boot(false); break; }
            const block = data.slice(16, 16 + u32(0));
            if (block.reduce((x, b) => x ^ b, 0xef) !== frame[4]) { this.reply(op, { error: 7 }); break; }
            this.region.packed.push(...block);
            this.reply(op);
            break;
        }
        case 0x12: {
            const bytes = this.o.inflate(new Uint8Array(this.region.packed));
            if (this.o.badWrites > 0) { this.o.badWrites--; bytes[100] ^= 1; }
            this.flash.set(bytes, this.region.offset);
            this.reply(op);
            break;
        }
        case 0x13: {
            const digest = this.o.md5(this.flash.slice(u32(0), u32(0) + u32(1)));
            this.reply(op, { data: digest.match(/../g).map(h => parseInt(h, 16)) });
            break;
        }
        default:
            this.reply(op);
        }
    }
}
