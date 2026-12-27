import assert from 'node:assert/strict';
import {chromium} from 'playwright-core';

const [defaultUrl, rasterUrl, vectorUrl] = process.argv.slice(2);
const route = '/maps/?point=42.5063,1.5218&point=42.5439,1.7336&profile=car';
const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkqPpfDwAEGAH/Gd0YtAAAAABJRU5ErkJggg==', 'base64');

const browser = await chromium.launch({channel: 'chrome', args: ['--enable-unsafe-swiftshader']});

/** Opens a page and records external requests, which are answered here and never leave the computer. */
async function open(url, {bypassCSP = false, answers = {}, settle = 3000} = {}) {
    const context = await browser.newContext({bypassCSP, viewport: {width: 1200, height: 800}, locale: 'en-US'});
    const page = await context.newPage();
    const origin = new URL(url).origin;
    const result = {page, context, external: [], internal: [], errors: [], roads: 0};
    page.on('pageerror', error => result.errors.push(error.message));
    await context.route(target => target.origin !== origin && target.protocol.startsWith('http'), handler => {
        const requested = handler.request().url();
        result.external.push(requested);
        const answer = answers[new URL(requested).origin];
        return answer
            ? handler.fulfill({headers: {'access-control-allow-origin': '*'}, ...answer(requested)})
            : handler.abort();
    });
    page.on('response', async response => {
        if (response.url().startsWith(origin)) result.internal.push(`${response.status()} ${response.url()}`);
        if (response.ok() && response.url().includes('.mvt')) result.roads += (await response.body()).length;
    });
    await page.goto(url);
    await page.waitForTimeout(settle);
    if (process.env.SCREENSHOTS) {
        await page.screenshot({path: `${process.env.SCREENSHOTS}/${tests++}.png`});
    }
    return result;
}

let tests = 0;
async function test(name, run) {
    await run();
    console.log(`ok - ${name}`);
}

try {
    // Without the policy, to test that the application itself does not attempt external requests
    await test('requests nothing external by default', async () => {
        const {context, external, internal, errors, page} = await open(defaultUrl + route, {bypassCSP: true});
        assert.deepEqual(external, []);
        assert.deepEqual(errors, []);
        assert.ok(internal.some(entry => /^200 .*\/route/.test(entry)), 'no route');
        assert.match(await page.locator('body').innerText(), /32\.5 ?km/);
        await context.close();
    });

    await test('shows the roads of the routing graph instead of a background map', async () => {
        // The server only returns all roads for higher zoom levels, so use a short route
        const {context, external, roads} = await open(`${defaultUrl}/maps/?point=42.5063,1.5218&point=42.5078,1.5300&profile=car`);
        assert.ok(roads > 10_000, `only ${roads} bytes of roads`);
        assert.deepEqual(external, []);
        await context.close();
    });

    await test('ignores a background map in the URL', async () => {
        const {context, external} = await open(`${defaultUrl}${route}&layer=OpenStreetMap`, {bypassCSP: true});
        assert.deepEqual(external, []);
        await context.close();
    });

    await test('works with the Content-Security-Policy', async () => {
        const {context, external, errors, page} = await open(defaultUrl + route);
        assert.deepEqual(external, []);
        assert.deepEqual(errors, []);
        const blocked = await page.evaluate(() => fetch('https://blocked.test/').then(() => false, () => true));
        assert.ok(blocked);
        assert.deepEqual(external, [], 'not blocked by the policy');
        await context.close();
    });

    for (const path of ['pt/', 'isochrone/', 'map-matching/']) {
        await test(`requests nothing external in ${path}`, async () => {
            const {context, external} = await open(`${defaultUrl}/maps/${path}`);
            assert.deepEqual(external, []);
            await context.close();
        });
    }

    await test('loads a configured raster map and address search', async () => {
        const {context, external, errors, page} = await open(rasterUrl + route, {
            answers: {
                'https://tiles.test': () => ({contentType: 'image/png', body: png}),
                'https://geocoding.test': () => ({json: {hits: []}}),
            },
        });
        assert.ok(external.some(entry => /^https:\/\/tiles\.test\/\d+\/\d+\/\d+\.png$/.test(entry)), 'no tiles');
        assert.match(await page.locator('body').innerText(), /OpenStreetMap\s+contributors, Test "tiles"/);
        await page.locator('input[type=text]').first().fill('Canillo');
        await page.waitForTimeout(1500);
        assert.ok(external.some(entry => entry.startsWith('https://geocoding.test/api/geocode?')), 'no address search');
        assert.deepEqual(external.filter(entry => !/^https:\/\/(tiles|geocoding)\.test\//.test(entry)), []);
        assert.deepEqual(errors, []);
        await context.close();
    });

    await test('loads a configured vector map', async () => {
        const style = {
            version: 8,
            sources: {test: {type: 'vector', tiles: ['https://vector.test/{z}/{x}/{y}.pbf'], maxzoom: 14}},
            layers: [
                {id: 'background', type: 'background', paint: {'background-color': '#eeeeee'}},
                {id: 'roads', type: 'line', source: 'test', 'source-layer': 'roads'},
            ],
        };
        const {context, external, errors} = await open(vectorUrl + route, {
            answers: {
                'https://style.test': () => ({json: style}),
                'https://vector.test': () => ({contentType: 'application/x-protobuf', body: Buffer.alloc(0)}),
            },
        });
        assert.ok(external.includes('https://style.test/style.json'), 'no style');
        assert.ok(external.some(entry => entry.startsWith('https://vector.test/')), 'no vector tiles');
        assert.deepEqual(external.filter(entry => !/^https:\/\/(style|vector)\.test\//.test(entry)), []);
        assert.deepEqual(errors, []);
        await context.close();
    });
} finally {
    await browser.close();
}
