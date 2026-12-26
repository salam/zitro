// The installer page itself (install.html, install.js) in headless Chromium, with a simulated stick behind Web Serial.
// PLAYWRIGHT=<folder of the playwright package> node page_test.mjs [part of a test's name]; CHROMIUM=<binary> for another browser
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { createRequire } from 'node:module';
import { extname, join, normalize } from 'node:path';
import { fileURLToPath } from 'node:url';
import { inflateSync } from 'node:zlib';
import { makePackage } from './fake_package.mjs';
import { runTests } from './run_tests.mjs';

const { chromium } = createRequire(import.meta.url)(process.env.PLAYWRIGHT);
const HERE = fileURLToPath(new URL('.', import.meta.url));
const SITE = join(HERE, '../../webpage2');
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.css': 'text/css', '.json': 'application/json', '.svg': 'image/svg+xml' };
const packs = { plus2: makePackage('plus2'), sticks3: makePackage('sticks3') };
const requests = [];

const server = createServer(async (req, res) => {
    const path = decodeURIComponent(new URL(req.url, 'http://x').pathname);
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const body = Buffer.concat(chunks);
    if (path === '/__inflate') return res.end(inflateSync(body));
    requests.push(req.url + ' ' + body);
    const firmware = path.match(/^\/downloads\/firmware\/[^/]+\/(plus2|sticks3)\/(.+)$/);
    try {
        const data = firmware
            ? firmware[2] === 'manifest.json' ? JSON.stringify(packs[firmware[1]].manifest) : packs[firmware[1]].files[`${firmware[1]}/${firmware[2]}`]
            : readFileSync(path === '/__fake_stick.mjs' ? join(HERE, 'fake_stick.mjs') : join(SITE, normalize(path)));
        res.setHeader('Content-Type', TYPES[extname(path)] || 'application/octet-stream');
        res.end(data);
    } catch (e) {
        res.statusCode = 404;
        res.end();
    }
});
await new Promise(done => server.listen(0, '127.0.0.1', done));
const BASE = `http://127.0.0.1:${server.address().port}/`;
const browser = await chromium.launch(process.env.CHROMIUM ? { executablePath: process.env.CHROMIUM } : {});

async function open({ chip = 'sticks3', stick = {}, address = 'install.html?lang=en', width = 1100 } = {}) {
    const context = await browser.newContext({ viewport: { width, height: 900 } });
    await context.route(url => !url.href.startsWith(BASE), route => route.abort());  // No outside requests
    await context.addInitScript(({ chip, stick }) => {
        if (!location.pathname.endsWith('/install.html')) return;  // The empty page before
        const made = Promise.all([import('/__fake_stick.mjs'), import('/flasher.js?v=1.2.0')]).then(([{ FakeStick }, { md5 }]) => {
            // The simulated flash unpacks synchronously, which a browser only offers through a request
            const inflate = (data) => {
                const xhr = new XMLHttpRequest();
                xhr.open('POST', '/__inflate', false);
                xhr.overrideMimeType('text/plain; charset=x-user-defined');
                xhr.send(data);
                return Uint8Array.from(xhr.responseText, c => c.charCodeAt(0) & 0xff);
            };
            return window.stick = new FakeStick({ chip, inflate, md5, ...stick });
        });
        window.asked = [];
        Object.defineProperty(navigator, 'serial', { value: {
            requestPort: async (options) => { window.asked.push(options); return made; },
            getPorts: async () => [await made]
        } });
    }, { chip, stick });
    const page = await context.newPage();
    const said = [];
    page.on('console', m => said.push(m.text()));
    page.on('pageerror', e => said.push('ERROR ' + e.message));
    await page.goto(BASE + address);
    await page.waitForSelector('#installBtn:visible');
    const install = async () => {
        await page.click('#installBtn');
        await page.waitForSelector('#stateDone:not(.hidden)', { timeout: 60000 });
    };
    return {
        page, said, install,
        provisioned: () => page.evaluate(() => window.stick.provisioned),
        text: (id) => page.textContent('#' + id),
        async noTrace(...secrets) {
            const seen = await page.evaluate(() => [location.href, JSON.stringify({ ...localStorage }), JSON.stringify({ ...sessionStorage }),
                document.cookie, document.getElementById('installLog').textContent, document.body.innerText].join('\n'));
            for (const secret of secrets) {
                assert.ok(!seen.includes(secret), 'not on the page, in its address or its storage');
                assert.ok(!said.some(l => l.includes(secret)), 'not on the console');
                assert.ok(!requests.some(r => r.includes(secret)), 'not in a request');
            }
            assert.ok(!said.some(l => l.startsWith('ERROR')), said.join('\n'));
        }
    };
}

const OPENAI = 'sk-proj-' + 'a'.repeat(150), CLAUDE = 'sk-ant-' + 'c'.repeat(90), LINK = 'sk-link-' + 'l'.repeat(60);

const tests = {
    'nothing entered: nothing sent': async () => {
        const p = await open();
        await p.install();
        assert.equal(await p.provisioned(), undefined);
        assert.ok(await p.page.isVisible('#doneNew'));
        assert.ok(!await p.page.isVisible('#settingsResult'));
    },
    'WiFi and OpenAI key, on both sticks': async () => {
        for (const chip of ['sticks3', 'plus2']) {
            const p = await open({ chip });
            await p.page.fill('#wifiName', 'Büro "5"');
            await p.page.fill('#wifiPassword', ' geheim wort ');
            await p.page.fill('#aiKey', ` ${OPENAI}\t`);
            await p.install();
            assert.deepEqual(await p.provisioned(), { ssid: 'Büro "5"', password: ' geheim wort ', provider: 'openai', apiKey: OPENAI });
            assert.match(await p.text('settingsResult'), /^Your WiFi and your AI key are on the stick too\./);
            assert.ok(!await p.page.isVisible('#settingsBtn'));
            assert.equal(await p.page.inputValue('#aiKey') + await p.page.inputValue('#wifiPassword') + await p.page.inputValue('#wifiName'), '');
            await p.noTrace(OPENAI, 'geheim wort');
        }
    },
    'WiFi only: the AI service on the stick stays': async () => {
        const p = await open();
        await p.page.selectOption('#aiService', 'anthropic');
        await p.page.fill('#wifiName', 'Offen');
        await p.install();
        assert.deepEqual(await p.provisioned(), { ssid: 'Offen', password: '' });
        assert.match(await p.text('settingsResult'), /^Your WiFi is on the stick too\./);
    },
    'the other AI services, each with its fields and its link': async () => {
        const cases = [
            ['anthropic', { aiKey: CLAUDE, voiceKey: OPENAI }, { provider: 'anthropic', claudeKey: CLAUDE, apiKey: OPENAI }, 'https://platform.claude.com/settings/keys'],
            ['infomaniak', { aiKey: 'token-123456', ikProduct: '12345' }, { provider: 'infomaniak', ikKey: 'token-123456', ikProduct: '12345' }, 'https://manager.infomaniak.com/'],
            ['custom', { aiKey: 'abcdefgh', customUrl: 'https://ai.example/v1', customModel: 'm1' },
                { provider: 'custom', customKey: 'abcdefgh', customUrl: 'https://ai.example/v1', customModel: 'm1' }, null]
        ];
        for (const [service, fields, expected, link] of cases) {
            const p = await open();
            await p.page.selectOption('#aiService', service);
            for (const [id, value] of Object.entries(fields)) await p.page.fill('#' + id, value);
            const links = await p.page.$$eval('#aiKey ~ [data-service] a', all => all.filter(a => a.offsetParent).map(a => a.href));
            assert.deepEqual(links, link ? [link] : []);
            await p.install();
            assert.deepEqual(await p.provisioned(), expected);
            await p.noTrace(CLAUDE, OPENAI);
        }
    },
    'switching to OpenAI leaves the hidden fields out': async () => {
        const p = await open();
        await p.page.selectOption('#aiService', 'anthropic');
        await p.page.fill('#voiceKey', LINK);
        await p.page.selectOption('#aiService', 'openai');
        await p.page.fill('#aiKey', OPENAI);
        await p.install();
        assert.deepEqual(await p.provisioned(), { provider: 'openai', apiKey: OPENAI });
    },
    'mistakes are named before the USB dialog opens': async () => {
        const cases = [
            ['openai', { wifiPassword: 'long enough' }, 'wifiName'], ['openai', { wifiName: 'ü'.repeat(17) }, 'wifiName'],
            ['openai', { wifiName: 'a', wifiPassword: 'short' }, 'wifiPassword'], ['openai', { aiKey: 'sk 123456789' }, 'aiKey'],
            ['openai', { aiKey: CLAUDE }, 'aiKey'], ['anthropic', { voiceKey: OPENAI }, 'aiKey'],
            ['anthropic', { aiKey: CLAUDE, voiceKey: CLAUDE }, 'voiceKey'], ['infomaniak', { aiKey: 'token-123456' }, 'ikProduct'],
            ['custom', { aiKey: 'abcdefgh', customUrl: 'http://a', customModel: 'm' }, 'customUrl'],
            ['custom', { aiKey: 'abcdefgh', customUrl: 'https://a' }, 'customModel']
        ];
        const p = await open();
        for (const [service, fields, wrong] of cases) {
            await p.page.reload();
            await p.page.selectOption('#aiService', service);
            for (const [id, value] of Object.entries(fields)) await p.page.fill('#' + id, value);
            await p.page.click('#installBtn');
            const shown = await p.page.$$eval('.field-error', all => all.filter(e => e.offsetParent).map(e => e.id));
            assert.deepEqual(shown, [wrong + 'Error'], JSON.stringify(fields));
            assert.equal(await p.page.evaluate(() => document.activeElement.id), wrong);
            assert.equal(await p.page.evaluate(() => window.asked.length), 0);
        }
    },
    'the link\'s key: only when ticked, a typed key wins, and it serves as the voice key': async () => {
        const address = `install.html?lang=en#k=${LINK}`;
        let p = await open({ address });
        await p.page.fill('#wifiName', 'Offen');
        await p.install();
        assert.deepEqual(await p.provisioned(), { ssid: 'Offen', password: '' });

        p = await open({ address });
        await p.page.check('#useKey');
        await p.install();
        assert.deepEqual(await p.provisioned(), { provider: 'openai', apiKey: LINK });
        await p.noTrace(LINK);

        p = await open({ address });
        await p.page.check('#useKey');
        await p.page.fill('#aiKey', OPENAI);
        await p.install();
        assert.deepEqual(await p.provisioned(), { provider: 'openai', apiKey: OPENAI });

        p = await open({ address });
        await p.page.check('#useKey');
        await p.page.selectOption('#aiService', 'anthropic');
        await p.page.fill('#aiKey', CLAUDE);
        await p.install();
        assert.deepEqual(await p.provisioned(), { provider: 'anthropic', claudeKey: CLAUDE, apiKey: LINK });
    },
    'settings that did not arrive are sent again without an install': async () => {
        const p = await open({ stick: { silentProvision: true } });
        await p.page.fill('#wifiName', 'Offen');
        await p.page.fill('#aiKey', OPENAI);
        await p.install();
        assert.match(await p.text('settingsResult'), /haven't arrived yet/);
        await p.page.evaluate(() => { window.stick.o.silentProvision = false; });
        await p.page.click('#settingsBtn');
        await p.page.waitForFunction(() => /are on the stick too/.test(document.getElementById('settingsResult').textContent));
        assert.deepEqual(await p.provisioned(), { ssid: 'Offen', password: '', provider: 'openai', apiKey: OPENAI });
        assert.equal(await p.page.evaluate(() => window.stick.restarts), 1, 'installed once');
        await p.noTrace(OPENAI);
        // The next stick gets none of it
        await p.page.click('#againBtn');
        await p.page.evaluate(() => { window.stick.provisioned = undefined; });
        await p.install();
        assert.equal(await p.provisioned(), undefined);
        assert.ok(!await p.page.isVisible('#settingsResult'));
    },
    'the password shows on request': async () => {
        const p = await open();
        assert.equal(await p.page.getAttribute('#wifiPassword', 'type'), 'password');
        await p.page.check('#showSecrets');
        assert.equal(await p.page.getAttribute('#wifiPassword', 'type'), 'text');
    }
};

// All 40 languages, in four parts that run at the same time
const languages = readdirSync(join(SITE, 'i18n')).map(f => f.replace('.json', ''));
assert.equal(languages.length, 40);
for (let part = 0; part < 4; part++) {
    const some = languages.filter((_, i) => i % 4 === part);
    tests[`fits a narrow window: ${some.join(' ')}`] = async () => {
        const p = await open({ width: 360 });
        for (const lang of some) {
            await p.page.goto(`${BASE}install.html?lang=${lang}`);
            await p.page.waitForFunction(l => document.documentElement.lang === l, lang);
            await p.page.selectOption('#aiService', 'infomaniak');
            const wide = await p.page.evaluate(() => document.documentElement.scrollWidth - innerWidth);
            assert.ok(wide <= 0, `${lang}: ${wide} px too wide`);
            if (process.env.SHOTS) await (await p.page.$('#installer')).screenshot({ path: join(process.env.SHOTS, `${lang}.png`) });
        }
    };
}

const failed = await runTests(tests, process.argv[2]);
await browser.close();
server.close();
console.log(failed ? `${failed} failed` : 'installer page: all tests passed');
process.exit(failed ? 1 : 0);
