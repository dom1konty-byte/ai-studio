// Сквозной тест: два независимых «человека» (контекста браузера) в эмуляторах. Запуск: npm run e2e
import { createRequire } from 'node:module';
import assert from 'node:assert/strict';
import { mkdirSync } from 'node:fs';

const require = createRequire(import.meta.url);
// playwright стоит как devDependency (npm ci); локально можно и через NODE_PATH
const { chromium } = require('playwright');

const BASE = process.env.BASE_URL || 'http://127.0.0.1:5000';
const SHOTS = new URL('../docs/screens/', import.meta.url).pathname;
mkdirSync(SHOTS, { recursive: true });

const browser = await chromium.launch();
const errors = [];
let step = 0;
const log = (m) => console.log(`${String(++step).padStart(2, '0')}. ${m}`);

async function person(name, viewport = { width: 360, height: 740 }) {
  const ctx = await browser.newContext({ viewport, deviceScaleFactor: 1, locale: 'ru-RU', serviceWorkers: 'allow' });
  const page = await ctx.newPage();
  page.on('console', (m) => { if (m.type() === 'error' || m.type() === 'warning') errors.push(`[${name}] ${m.type()}: ${m.text()}`); });
  page.on('pageerror', (e) => errors.push(`[${name}] pageerror: ${e.message}`));
  await page.goto(BASE + '/');
  return { ctx, page, name };
}
const shot = (p, file) => p.screenshot({ path: SHOTS + file });
const noHScroll = async (p) => assert.ok(await p.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth), 'горизонтальная прокрутка');

// SDK и страница не должны тянуть ничего внешнего (CSP script-src 'self')
const A = await person('A');
await A.page.locator('#auth-start').waitFor();
await shot(A.page, 'auth-360.png');
await noHScroll(A.page);

// 1. A создаёт код
await A.page.click('#btn-create');
await A.page.locator('#auth-show').waitFor();
const codeShown = (await A.page.locator('#code-out').textContent()).trim();
assert.match(codeShown, /^[2-9A-HJKMNP-Z]{4}-[2-9A-HJKMNP-Z]{4}-[2-9A-HJKMNP-Z]{4}$/);
await shot(A.page, 'waiting-360.png');
log(`A создал код ${codeShown}`);

// неверный код у B
const B = await person('B');
await B.page.click('#btn-have');
await B.page.fill('#code-in', 'ZZZZ-ZZZZ-ZZZZ');
await B.page.click('#btn-enter');
await B.page.locator('#auth-error', { hasText: 'Неверный код' }).waitFor();
await shot(B.page, 'auth-error-360.png');
log('B: неверный код -> «Неверный код»');

// 2. B вводит код (с маской: вводим без дефисов, в нижнем регистре)
await B.page.fill('#code-in', codeShown.replaceAll('-', '').toLowerCase());
assert.equal(await B.page.inputValue('#code-in'), codeShown);
await B.page.click('#btn-enter');
await B.page.locator('#chat').waitFor({ state: 'visible' });
await A.page.locator('#chat').waitFor({ state: 'visible' });
log('B вошёл, у A чат открылся сам');
await B.page.locator('#empty').waitFor({ state: 'visible' });
assert.equal((await B.page.locator('#partner-name').textContent()).trim(), 'Собеседник');
assert.equal((await B.page.locator('#avatar').textContent()).trim(), 'С');

// 3. обмен текстом в обе стороны
await A.page.fill('#input', 'Привет! Ты дома?');
await A.page.click('#btn-send');
await B.page.locator('#feed .theirs .text', { hasText: 'Привет! Ты дома?' }).waitFor();
log('A -> B: текст дошёл без перезагрузки');
await B.page.fill('#input', 'Почти. Скоро!');
await B.page.press('#input', 'Enter');
await A.page.locator('#feed .theirs .text', { hasText: 'Почти. Скоро!' }).waitFor();
log('B -> A: текст дошёл (Enter отправляет)');
// XSS: текст выводится как текст
await A.page.fill('#input', '<img src=x onerror=alert(1)><b>жирный</b>');
await A.page.press('#input', 'Enter');
await B.page.locator('#feed .theirs .text', { hasText: '<b>жирный</b>' }).waitFor();
assert.equal(await B.page.locator('#feed .text img, #feed .text b').count(), 0);
log('HTML в тексте не исполняется');

// 4. прочитано ✓✓ (чат у B открыт и виден)
await A.page.locator('#feed .mine .ticks[aria-label="прочитано"]').first().waitFor();
log('A видит ✓✓ «прочитано»');

// 5. «печатает…» и «онлайн»
await B.page.locator('#input').pressSequentially('набираю', { delay: 40 });
await A.page.locator('#status.is-typing', { hasText: 'печатает…' }).waitFor();
log('A видит «печатает…»');
await B.page.fill('#input', '');
await B.page.locator('#input').fill('ok');
await B.page.press('#input', 'Enter');
await A.page.locator('#status.is-online', { hasText: 'онлайн' }).waitFor({ timeout: 15000 });
log('A видит «онлайн»');

// 6. фото
const png = async (p, w, h, label) => Buffer.from(await p.evaluate(([w, h, label]) => {
  const c = document.createElement('canvas'); c.width = w; c.height = h;
  const g = c.getContext('2d');
  const gr = g.createLinearGradient(0, 0, w, h); gr.addColorStop(0, '#E58AA0'); gr.addColorStop(1, '#2A0F18');
  g.fillStyle = gr; g.fillRect(0, 0, w, h);
  g.fillStyle = '#FFC56B'; g.font = 'bold 120px sans-serif'; g.fillText(label, 60, h / 2);
  return c.toDataURL('image/png').split(',')[1];
}, [w, h, label]), 'base64');

const tooBig = { name: 'big.png', mimeType: 'image/png', buffer: Buffer.alloc(11 * 1024 * 1024) };
await A.page.setInputFiles('#file', tooBig);
await A.page.locator('#toast', { hasText: 'Файл больше 10 МБ' }).waitFor();
await shot(A.page, 'toast-big-360.png');
log('A: файл 11 МБ отклонён до загрузки');
await A.page.setInputFiles('#file', { name: 'x.txt', mimeType: 'text/plain', buffer: Buffer.from('hi') });
await A.page.locator('#toast', { hasText: 'Нужна картинка' }).waitFor();
log('A: text/plain отклонён');

await A.page.setInputFiles('#file', { name: 'pic.png', mimeType: 'image/png', buffer: await png(A.page, 800, 600, 'Dmr') });
await B.page.locator('#feed .theirs .photo img').waitFor();
await B.page.waitForFunction(() => { const i = document.querySelector('#feed .theirs .photo img'); return i && i.complete && i.naturalWidth === 800; });
log('B получил фото 800x600 (оригинал)');
await A.page.locator('#feed .mine .photo img').waitFor();
await B.page.click('#feed .theirs .photo');
await B.page.waitForFunction(() => document.getElementById('viewer').open);
await B.page.waitForFunction(() => { const i = document.getElementById('viewer-img'); return i.complete && i.naturalWidth === 800; });
await shot(B.page, 'viewer-360.png');
await B.page.keyboard.press('Escape');
await B.page.waitForFunction(() => !document.getElementById('viewer').open);
assert.equal(await B.page.locator('#chat').isVisible(), true);
log('B: просмотр фото открывается и закрывается (Esc), чат остался');

// 7. третий с тем же кодом
const C = await person('C');
C.page.removeAllListeners('console'); // отказ правил может писать в консоль — это ожидаемо
await C.page.click('#btn-have');
await C.page.fill('#code-in', codeShown);
await C.page.click('#btn-enter');
await C.page.locator('#auth-error', { hasText: 'Код занят двумя' }).waitFor();
assert.equal(await C.page.locator('#chat').isVisible(), false);
await shot(C.page, 'busy-360.png');
log('C: «Код занят двумя»');
await C.ctx.close();

// 8. скриншоты чата
await A.page.waitForTimeout(500);
await noHScroll(A.page);
await shot(A.page, 'chat-360.png');
await A.page.setViewportSize({ width: 1280, height: 800 });
await A.page.waitForTimeout(300);
await noHScroll(A.page);
await shot(A.page, 'chat-1280.png');
await A.page.setViewportSize({ width: 360, height: 740 });
log('скриншоты 360 и 1280 сохранены');

// 9. меню: сбросить второго -> B выкинут, заходит снова, история на месте
await A.page.click('#btn-menu');
await A.page.click('[data-act="reset"]');
await shot(A.page, 'confirm-360.png');
await A.page.click('#confirm-ok');
await A.page.locator('#auth-show').waitFor({ state: 'visible' });
await B.page.locator('#auth-note', { hasText: 'Тебя сбросили' }).waitFor();
await B.page.click('#btn-have');
await B.page.fill('#code-in', codeShown);
await B.page.click('#btn-enter');
await B.page.locator('#chat').waitFor({ state: 'visible' });
await B.page.locator('#feed .theirs .text', { hasText: 'Привет! Ты дома?' }).waitFor();
await A.page.locator('#chat').waitFor({ state: 'visible' });
log('сброс второго: B вернулся, история сохранилась');


// 9b. «Выйти»: код и кеш стёрты, вход тем же кодом возвращает в своё место с историей (без «Сбросить второго»)
await A.page.click('#btn-menu');
await A.page.click('[data-act="logout"]');
await A.page.click('#confirm-ok');
await A.page.waitForFunction(() => !localStorage.getItem('dmr.code') && document.getElementById('auth-start') && !document.getElementById('auth-start').hidden && document.getElementById('splash').hidden);
assert.equal(await A.page.evaluate(() => localStorage.getItem('dmr.code')), null);
await A.page.click('#btn-have');
await A.page.fill('#code-in', codeShown);
await A.page.click('#btn-enter');
await A.page.locator('#chat').waitFor({ state: 'visible' });
await A.page.locator('#feed .mine .text', { hasText: 'Привет! Ты дома?' }).waitFor();
log('«Выйти»: код стёрт, тот же код вернул в чат с историей');

// 9c. имя собеседника: локально, по умолчанию «Собеседник»
await A.page.click('#btn-menu');
await A.page.click('[data-act="rename"]');
await A.page.fill('#rename-input', 'Любимая');
await A.page.press('#rename-input', 'Enter');
await A.page.waitForFunction(() => document.getElementById('partner-name').textContent === 'Любимая');
assert.equal((await A.page.locator('#avatar').textContent()).trim(), 'Л');
await A.page.reload();
await A.page.locator('#chat').waitFor({ state: 'visible' });
assert.equal((await A.page.locator('#partner-name').textContent()).trim(), 'Любимая');
assert.equal((await B.page.locator('#partner-name').textContent()).trim(), 'Собеседник');
log('имя собеседника: сохраняется на устройстве, у второго не меняется');

// 9d. «Показать ещё»: >100 сообщений, подгрузка старых не считается новыми и не сдвигает ленту
await A.page.evaluate(async () => {
  const { sendText } = await import('/js/chat.js');
  const { pairIdFor, saved } = await import('/js/pair.js');
  const pid = await pairIdFor(saved.code);
  for (let i = 0; i < 6; i++) {
    await Promise.all(Array.from({ length: 20 }, (_, k) => sendText(pid, saved.side, `массовое ${i * 20 + k + 1}`)));
  }
});
await B.page.locator('#feed .theirs .text', { hasText: 'массовое 120' }).waitFor({ timeout: 30000 });
await B.page.locator('#feed .more').waitFor();
assert.equal(await B.page.locator('#feed .msg').count(), 100);
await B.page.evaluate(() => { document.getElementById('feed').scrollTop = 0; });
const anchor = await B.page.evaluate(() => {
  const el = document.querySelector('#feed .msg');
  return { text: el.textContent, top: el.getBoundingClientRect().top, fresh: document.querySelectorAll('#feed .msg.fresh').length };
});
await B.page.click('#feed .more');
await B.page.waitForFunction(() => document.querySelectorAll('#feed .msg').length > 100);
await B.page.waitForFunction(() => !document.querySelector('#feed .more'));
const after = await B.page.evaluate((text) => {
  const el = [...document.querySelectorAll('#feed .msg')].find((m) => m.textContent === text);
  return { top: el.getBoundingClientRect().top, fresh: document.querySelectorAll('#feed .msg.fresh').length,
    jump: document.getElementById('jump-count').textContent, count: document.querySelectorAll('#feed .msg').length };
}, anchor.text);
assert.ok(Math.abs(after.top - anchor.top) <= 12, `лента сдвинулась: ${anchor.top} -> ${after.top}`);
assert.equal(after.fresh, anchor.fresh, 'подгруженные старые анимируются как новые');
assert.equal(after.jump, '', 'подгруженные старые посчитаны непрочитанными');
assert.ok(after.count > 120);
await B.page.evaluate(() => { const f = document.getElementById('feed'); f.scrollTop = f.scrollHeight; });
log(`«Показать ещё»: загружено ${after.count} сообщений, позиция сохранена, непрочитанных нет`);

// 9e. старт без связи и без кеша: «Нет связи» + «Повторить», код не стёрт
{
  const E = await browser.newContext({ viewport: { width: 360, height: 740 }, locale: 'ru-RU', serviceWorkers: 'allow' });
  const ep = await E.newPage();
  await ep.goto(BASE + '/');
  await ep.locator('#auth-start').waitFor();
  await ep.evaluate(() => navigator.serviceWorker.ready);
  await ep.evaluate((c) => { localStorage.setItem('dmr.code', c); localStorage.setItem('dmr.side', 'b'); }, codeShown);
  await E.setOffline(true);
  await ep.reload();
  await ep.locator('#splash-retry').waitFor({ state: 'visible', timeout: 15000 });
  assert.match(await ep.locator('#splash-msg').textContent(), /Нет связи/);
  assert.equal(await ep.evaluate(() => localStorage.getItem('dmr.code')), codeShown);
  await E.close();
  log('старт офлайн без кеша: «Нет связи» + «Повторить», код сохранён');
}

// 10. SW и офлайн
await A.page.evaluate(() => navigator.serviceWorker.ready);
await A.page.reload();
await A.page.locator('#chat').waitFor({ state: 'visible' });
await A.page.evaluate(() => navigator.serviceWorker.ready);
const consoleErrorsBeforeOffline = errors.length;
await A.ctx.setOffline(true);
await A.page.locator('#netbar').waitFor({ state: 'visible' });
await shot(A.page, 'offline-bar-360.png');
await A.page.fill('#input', 'отправлю, когда появится сеть');
await A.page.press('#input', 'Enter');
await A.page.locator('#feed .mine .text', { hasText: 'отправлю, когда появится сеть' }).waitFor();
log('офлайн: полоса «Нет сети», сообщение встало в очередь');
await A.ctx.setOffline(false);
await B.page.locator('#feed .theirs .text', { hasText: 'отправлю, когда появится сеть' }).waitFor({ timeout: 20000 });
log('сеть вернулась: сообщение доставлено');

// оболочка из кеша без сети
const D = await A.ctx.newPage();
await D.goto(BASE + '/');
await D.evaluate(() => navigator.serviceWorker.ready);
await A.ctx.setOffline(true);
await D.reload();
assert.ok((await D.locator('#chat, #auth').count()) > 0, 'оболочка не открылась офлайн');
await D.close();
await A.ctx.setOffline(false);
log('страница открывается без сети из кеша SW');

const res = await fetch(BASE + '/offline.html');
assert.equal(res.status, 200);
const manifest = await (await fetch(BASE + '/manifest.webmanifest')).json();
assert.equal(manifest.short_name, 'Dmr');

await browser.close();

// ошибки консоли (до офлайн-проверки)
const real = errors.slice(0, consoleErrorsBeforeOffline);
if (real.length) { console.error('ОШИБКИ КОНСОЛИ:\n' + real.join('\n')); process.exit(1); }
console.log(`\nE2E OK: ${step} шагов, ошибок консоли нет`);
