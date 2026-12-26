// A made-up firmware package, laid out like the real ones (installer/scripts/package_firmware.py)
import { createHash, randomBytes } from 'node:crypto';

const sha256 = (data) => createHash('sha256').update(data).digest('hex');
const BOARDS = {
    plus2: { chip: 'esp32', id: 0, bootloader: 0x1000, wipes: [{ name: 'Old installer settings', offset: 0x670000, size: 4096 }] },
    sticks3: { chip: 'esp32s3', id: 9, bootloader: 0, wipes: [] }
};

export function makePackage(board) {
    const { chip, id, bootloader, wipes } = BOARDS[board];
    const files = {};
    const parts = [['bootloader.bin', bootloader, 20224], ['partitions.bin', 0x8000, 3072],
        ['boot_app0.bin', 0xe000, 8192], ['application.bin', 0x10000, 400000]].map(([file, offset, size]) => {
        // Half random, half zeros; random bytes include those SLIP has to escape
        const data = new Uint8Array(Buffer.concat([randomBytes(size / 2), Buffer.alloc(size / 2)]));
        if (file === 'bootloader.bin' || file === 'application.bin') {
            data.set([0xe9, 4, 2, 0x2f]);
            data.set([id, 0], 12);
        }
        files[`${board}/${file}`] = data;
        return { name: file, file, offset, size, sha256: sha256(data) };
    });
    return { manifest: { firmware: 'test', chip, minFlashBytes: 8388608, parts, wipes: structuredClone(wipes) }, files };
}
