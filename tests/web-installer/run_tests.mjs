// Runs independent tests, a few at a time: they mostly wait for simulated sticks. Returns how many failed.
export async function runTests(tests, only, say = console.log, atOnce = 4) {
    const queue = Object.entries(tests).filter(([name]) => !only || name.includes(only));
    let failed = 0;
    const worker = async () => {
        for (let next; (next = queue.shift());) {
            const [name, test] = next;
            const start = Date.now();
            try {
                await test();
                say(`  ok    ${name} (${((Date.now() - start) / 1000).toFixed(1)} s)`);
            } catch (e) {
                failed++;
                say(`  FAIL  ${name}\n${e.stack}`);
            }
        }
    };
    await Promise.all(Array.from({ length: atOnce }, worker));
    return failed;
}
