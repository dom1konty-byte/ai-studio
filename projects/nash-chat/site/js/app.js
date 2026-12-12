// Точка входа: экраны «вход» и «чат», связка модулей.
import { ensureUser, wipeLocalData } from './firebase.js';
import {
  PairError, generateCode, formatCode, isCompleteCode, enterPair, resetOther, watchPair, saved,
} from './pair.js';
import { subscribeMessages, sendText, markReceived } from './chat.js';
import { startHeartbeat, noteTyping, clearTyping, watchPartner } from './presence.js';
import {
  checkFile, imageUrl, uploads, startUpload, retryUpload, cancelUpload, clearPhotoCaches,
} from './photos.js';
import { $, buildEntries, renderFeed, resetFeed, lastSeenText } from './ui.js';

const PAGE = 100;
const st = {
  code: null, pairId: null, side: null,
  pairData: null, chatOpen: false,
  msgs: [], loaded: false, count: PAGE, hasMore: false,
  failedTexts: new Map(), seen: new Set(), unread: 0, stick: true,
  unsubs: [], pairUnsub: null, gen: 0, feedError: false, loadTimer: 0, skipFresh: null,
};
const KEY_NAME = 'dmr.partner';
const DEFAULT_NAME = 'Собеседник';
const START_TIMEOUT_MS = 6000;
const LOAD_TIMEOUT_MS = 8000;
const partnerOf = (s) => (s === 'a' ? 'b' : 'a');

/* ---------- экран входа ---------- */
const panels = ['auth-start', 'auth-show', 'auth-form'];
function showPanel(id) {
  for (const p of panels) $(p).hidden = p !== id;
  $('auth-note').textContent = '';
}
let startTimer = 0;
function hideSplash() {
  clearTimeout(startTimer);
  $('splash').hidden = true;
}
/** Заставка вместо пустого экрана. Если за 6 с ничего не пришло — «Нет связи» и «Повторить». */
function showSplash(text = 'Загрузка', wait = true) {
  $('auth').hidden = true;
  $('chat').hidden = true;
  $('splash').hidden = false;
  $('splash-msg').firstChild.textContent = text;
  $('splash-msg').querySelector('.dots').hidden = false;
  $('splash-retry').hidden = true;
  clearTimeout(startTimer);
  if (wait) startTimer = setTimeout(showSplashError, START_TIMEOUT_MS);
}
function showSplashError() {
  if (st.chatOpen || !$('auth').hidden) return;
  $('splash').hidden = false;
  $('splash-msg').firstChild.textContent = 'Нет связи';
  $('splash-msg').querySelector('.dots').hidden = true;
  $('splash-retry').hidden = false;
  $('splash-retry').focus();
}
$('splash-retry').addEventListener('click', () => { teardown(); boot(); });

function showAuth(panel = 'auth-start', note = '') {
  hideSplash();
  $('chat').hidden = true;
  $('auth').hidden = false;
  showPanel(panel);
  $('auth-note').textContent = note;
}
function showWaiting() {
  hideSplash();
  $('chat').hidden = true;
  $('auth').hidden = false;
  showPanel('auth-show');
  $('code-out').textContent = formatCode(st.code);
}

/** Вход в пару; результат устарел (был выход или новый вход) — ничего не делаем. */
async function enter(code, mode) {
  const g = ++st.gen;
  const r = await enterPair(code, mode);
  if (g !== st.gen) return;
  await begin(code, r);
}

const ERR_TEXT = { bad: 'Неверный код', busy: 'Код занят двумя', net: 'Нет связи. Попробуй ещё раз.' };
const errText = (e) => ERR_TEXT[e instanceof PairError ? e.kind : 'net'];

$('btn-create').addEventListener('click', async () => {
  const btn = $('btn-create');
  btn.disabled = true;
  try {
    const code = generateCode();
    await enter(code, 'create');
  } catch (e) {
    $('auth-note').textContent = errText(e);
  } finally { btn.disabled = false; }
});
$('btn-have').addEventListener('click', () => {
  showPanel('auth-form');
  $('code-in').value = '';
  $('auth-error').textContent = '';
  $('code-in').focus();
});
$('btn-back').addEventListener('click', () => showPanel('auth-start'));
$('btn-cancel-show').addEventListener('click', () => logout());

$('code-in').addEventListener('input', (e) => {
  e.target.value = formatCode(e.target.value);
  e.target.removeAttribute('aria-invalid');
  $('auth-error').textContent = '';
});
$('auth-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const input = $('code-in');
  const fail = (msg) => { $('auth-error').textContent = msg; input.setAttribute('aria-invalid', 'true'); input.focus(); };
  if (!isCompleteCode(input.value)) return fail('Неверный код');
  const btn = $('btn-enter');
  btn.disabled = true;
  try {
    await enter(input.value, 'join');
  } catch (err) {
    fail(errText(err));
  } finally { btn.disabled = false; }
});

let copyTimer = 0;
$('btn-copy').addEventListener('click', async () => {
  const b = $('btn-copy');
  try { await navigator.clipboard.writeText(formatCode(st.code)); } catch (_) { /* нет доступа к буферу */ }
  b.textContent = 'Скопировано ✓';
  clearTimeout(copyTimer);
  copyTimer = setTimeout(() => { b.textContent = 'Копировать'; }, 2000);
});

/* ---------- пара: ждём второго -> чат ---------- */
async function begin(code, { id, side }) {
  teardown();
  const g = ++st.gen;
  st.code = code; st.pairId = id; st.side = side;
  let uid;
  try { uid = await ensureUser(); } catch (_) { throw new PairError('net'); }
  if (g !== st.gen) return; // за это время был выход или другой вход
  st.pairUnsub = watchPair(id, (data, fromCache) => {
    const member = data && (data.a === uid || data.b === uid);
    if (!member && fromCache) return; // кеш может отставать (мы только что заняли слот) — ждём сервер
    if (!member) { logout('Тебя сбросили. Введи код снова.'); return; }
    st.pairData = data;
    if (data.a && data.b) openChat(); else { closeChat(); showWaiting(); }
  });
}

function teardown() {
  closeChat();
  if (st.pairUnsub) { st.pairUnsub(); st.pairUnsub = null; }
}

function clearSession() {
  st.gen++;
  teardown();
  saved.clear();
  st.code = st.pairId = st.side = null;
  st.failedTexts.clear();
  for (const id of [...uploads.keys()]) cancelUpload(id, () => {});
  clearPhotoCaches();
  resetFeed(feed);
}

/** Мягкий выход: сбросили второго или отмена на экране ожидания. */
function logout(note = '') {
  clearSession();
  showAuth('auth-start', note);
}

/**
 * «Выйти»: код, локальная история, кеш и имя собеседника стираются на этом устройстве.
 * Анонимный вход (uid) остаётся: с тем же кодом человек вернётся в своё место, «Сбросить второго» не нужен.
 */
async function fullLogout() {
  clearSession();
  localStorage.removeItem(KEY_NAME);
  showSplash('Выходим', false);
  await wipeLocalData();
  location.reload();
}

/* ---------- чат ---------- */
const feed = $('feed');
const nearBottom = () => feed.scrollHeight - feed.scrollTop - feed.clientHeight < 80;
const toBottom = () => { feed.scrollTop = feed.scrollHeight; };

function openChat() {
  if (st.chatOpen) return;
  st.chatOpen = true;
  st.loaded = false; st.msgs = []; st.count = PAGE; st.seen = new Set(); st.unread = 0; st.stick = true;
  resetFeed(feed);
  hideSplash();
  $('auth').hidden = true;
  $('chat').hidden = false;
  st.feedError = false;
  applyName();
  setStatus('', '');
  render();
  subscribeFeed();
  st.unsubs.push(startHeartbeat(st.pairId, st.side));
  st.unsubs.push(watchPartner(st.pairId, partnerOf(st.side), onPartner));
  updateNet();
  if (matchMedia('(pointer: fine)').matches) $('input').focus({ preventScroll: true });
}

function closeChat() {
  if (!st.chatOpen) return;
  st.chatOpen = false;
  st.unsubs.forEach((u) => u());
  st.unsubs = [];
  if (st.msgUnsub) { st.msgUnsub(); st.msgUnsub = null; }
  clearTimeout(st.loadTimer);
  closeMenu();
}

function subscribeFeed() {
  if (st.msgUnsub) st.msgUnsub();
  clearTimeout(st.loadTimer);
  const fail = () => {
    if (!st.chatOpen) return;
    if (st.loaded) { toast('Связь с сообщениями прервалась. Открой чат заново.'); return; }
    st.feedError = true;
    render();
  };
  // скелетон не вечный: нет ответа за 8 с — показываем ошибку с «Повторить»
  if (!st.loaded) st.loadTimer = setTimeout(fail, LOAD_TIMEOUT_MS);
  st.msgUnsub = subscribeMessages(st.pairId, st.count, onMessages, fail);
}

function onMessages(msgs, fromCache, hasMore) {
  const first = !st.loaded;
  // сервер ещё не ответил и кеш пуст — продолжаем показывать скелетон
  if (first && fromCache && msgs.length === 0 && navigator.onLine) return;
  clearTimeout(st.loadTimer);
  st.feedError = false;
  st.loaded = true;
  st.hasMore = hasMore;
  const wasNear = first || nearBottom();
  const firstTs = st.msgs.length ? st.msgs[0].createdAt : null;
  const fresh = msgs.filter((m) => !st.seen.has(m.id));
  // подгруженные «Показать ещё» старше всего, что уже было в ленте (даже если мы видели их раньше): это не новые сообщения
  const prevIds = new Set(st.msgs.map((m) => m.id));
  const older = first || firstTs == null ? [] : msgs.filter((m) => !prevIds.has(m.id) && m.createdAt < firstTs);
  const oldIds = new Set(older.map((m) => m.id));
  const live = fresh.filter((m) => !oldIds.has(m.id));
  const newcomers = live.filter((m) => !first && m.side !== st.side);
  const mineNew = live.some((m) => !first && m.side === st.side);
  msgs.forEach((m) => st.seen.add(m.id));
  const h0 = feed.scrollHeight;
  const top0 = feed.scrollTop;
  st.msgs = msgs;
  render(!first, oldIds);
  if (mineNew) toBottom();
  else if (older.length) feed.scrollTop = top0 + (feed.scrollHeight - h0); // держим то, что читали
  else if (wasNear) toBottom();
  else if (newcomers.length) { st.unread += newcomers.length; updateJump(); }
  markReceived(st.pairId, st.side, msgs, canRead());
}

const canRead = () => st.chatOpen && document.visibilityState === 'visible';

function render(animate = false, skipFresh = null) {
  const entries = buildEntries(st.msgs, st.side, uploads, st.failedTexts, { loading: !st.loaded, hasMore: st.hasMore, error: st.feedError });
  renderFeed(feed, entries, st.side, handlers(animate, skipFresh));
  $('empty').hidden = !(st.loaded && !st.msgs.length && !uploads.size && !st.failedTexts.size);
}

function handlers(animate, skipFresh) {
  return {
    animate,
    skipFresh,
    onMore: () => { st.count += PAGE; subscribeFeed(); },
    onRetryFeed: () => { st.feedError = false; subscribeFeed(); render(); },
    onImgLoad: () => { if (st.stick) toBottom(); },
    onOpenPhoto: openViewer,
    onRetryText: (id) => { const t = st.failedTexts.get(id); st.failedTexts.delete(id); render(); if (t) doSend(t); },
    onCancelUpload: (id) => cancelUpload(id, onUploadChange),
    onRetryUpload: (id) => retryUpload(st.pairId, st.side, id, onUploadChange),
  };
}

function onUploadChange() {
  if (!st.chatOpen) return;
  const was = nearBottom();
  render();
  if (was) toBottom();
}

function updateJump() {
  const show = !nearBottom();
  $('jump').hidden = !show;
  $('jump-count').textContent = st.unread ? String(st.unread) : '';
}
feed.addEventListener('scroll', () => {
  st.stick = nearBottom();
  if (st.stick) st.unread = 0;
  updateJump();
});
$('jump').addEventListener('click', () => { toBottom(); st.unread = 0; updateJump(); });

/* статус партнёра */
function setStatus(text, cls) {
  const s = $('status');
  s.textContent = text;
  s.className = 'chat__status' + (cls ? ' ' + cls : '');
}
function onPartner({ online, typing, lastSeen }) {
  if (typing) setStatus('печатает…', 'is-typing');
  else if (online) setStatus('онлайн', 'is-online');
  else if (lastSeen) setStatus(lastSeenText(lastSeen), '');
  else setStatus('ещё не заходил(а)', '');
}

/* отправка текста */
const input = $('input');
const sendBtn = $('btn-send');
function fit() {
  input.style.height = 'auto';
  input.style.height = Math.min(input.scrollHeight, 128) + 'px';
  sendBtn.disabled = !input.value.trim();
}
input.addEventListener('input', () => {
  fit();
  if (input.value.trim()) noteTyping(st.pairId, st.side);
});
input.addEventListener('keydown', (e) => {
  if (e.key === 'Enter' && !e.shiftKey && !e.isComposing && matchMedia('(pointer: fine)').matches) {
    e.preventDefault();
    submit();
  }
});
sendBtn.addEventListener('click', submit);

function submit() {
  const text = input.value.trim();
  if (!text) return;
  input.value = '';
  fit();
  clearTyping(st.pairId, st.side);
  doSend(text);
  input.focus({ preventScroll: true }); // клавиатура остаётся открытой
}
function doSend(text) {
  sendText(st.pairId, st.side, text).catch(() => {
    st.failedTexts.set('t' + Date.now() + Math.random().toString(36).slice(2, 6), text);
    onUploadChange();
  });
}

/* фото */
let toastTimer = 0;
function toast(msg) {
  const t = $('toast');
  t.textContent = msg;
  t.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { t.hidden = true; }, 4000);
}
$('btn-photo').addEventListener('click', () => $('file').click());
$('file').addEventListener('change', (e) => {
  const file = e.target.files[0];
  e.target.value = '';
  const err = checkFile(file);
  if (err) { toast(err); return; }
  startUpload(st.pairId, st.side, file, onUploadChange);
});

/* просмотр фото */
const viewer = $('viewer');
let viewerUrl = '';
async function openViewer(m) {
  const img = $('viewer-img');
  try { viewerUrl = await imageUrl(m.imagePath); } catch (_) { toast('Фото не загрузилось'); return; }
  img.src = viewerUrl;
  if (!viewer.open) {
    viewer.showModal();
    history.pushState({ viewer: 1 }, '');
  }
}
viewer.addEventListener('close', () => {
  if (history.state && history.state.viewer) history.back();
});
window.addEventListener('popstate', () => { if (viewer.open) viewer.close(); });
$('viewer-close').addEventListener('click', () => viewer.close());
viewer.addEventListener('click', (e) => { if (e.target === viewer || e.target === $('viewer-img')) viewer.close(); });
$('viewer-dl').addEventListener('click', async () => {
  try {
    const blob = await (await fetch(viewerUrl)).blob();
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = 'dmr-chat-' + Date.now() + '.' + (blob.type.split('/')[1] || 'jpg');
    document.body.append(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(a.href), 5000);
  } catch (_) { window.open(viewerUrl, '_blank', 'noopener'); }
});
let touchY = null;
let multiTouch = false;
viewer.addEventListener('touchstart', (e) => {
  if (e.touches.length > 1) { multiTouch = true; touchY = null; return; }
  multiTouch = false;
  touchY = e.touches[0].clientY;
}, { passive: true });
viewer.addEventListener('touchend', (e) => {
  const zoomed = window.visualViewport && window.visualViewport.scale > 1.05;
  if (touchY != null && !multiTouch && !zoomed && e.touches.length === 0 && e.changedTouches[0].clientY - touchY > 90) viewer.close();
  if (e.touches.length === 0) { touchY = null; multiTouch = false; }
});

/* меню и подтверждения */
const menu = $('menu');
function closeMenu() { menu.hidden = true; $('btn-menu').setAttribute('aria-expanded', 'false'); }
$('btn-menu').addEventListener('click', (e) => {
  e.stopPropagation();
  menu.hidden = !menu.hidden;
  $('btn-menu').setAttribute('aria-expanded', String(!menu.hidden));
  if (!menu.hidden) menu.querySelector('button').focus();
});
document.addEventListener('click', (e) => { if (!menu.contains(e.target)) closeMenu(); });
document.addEventListener('keydown', (e) => { if (e.key === 'Escape' && !menu.hidden) { closeMenu(); $('btn-menu').focus(); } });

function confirmDialog(title, text, okLabel) {
  const d = $('confirm');
  $('confirm-title').textContent = title;
  $('confirm-text').textContent = text;
  $('confirm-ok').textContent = okLabel;
  return new Promise((resolve) => {
    d.addEventListener('close', () => resolve(d.returnValue === 'yes'), { once: true });
    d.returnValue = 'no';
    d.showModal();
  });
}
menu.addEventListener('click', async (e) => {
  const act = e.target.closest('[data-act]')?.dataset.act;
  if (!act) return;
  closeMenu();
  if (act === 'logout') {
    if (await confirmDialog('Выйти?', 'Код и сообщения сотрутся на этом устройстве. На сервере чат останется: введи тот же код, и всё вернётся.', 'Выйти')) fullLogout();
  } else if (act === 'rename') {
    openRename();
  } else if (act === 'reset') {
    if (await confirmDialog('Сбросить второго?', 'Освободит место в паре. Нужно, если второй очистил браузер. Он введёт тот же код, и история останется.', 'Сбросить')) {
      try { await resetOther(st.pairId, st.side); } catch (_) { toast('Не получилось. Попробуй ещё раз.'); }
    }
  }
});

/* имя собеседника: хранится только на этом устройстве */
const storedName = () => (localStorage.getItem(KEY_NAME) || '').trim();
function applyName() {
  const n = storedName() || DEFAULT_NAME;
  $('partner-name').textContent = n;
  $('avatar').textContent = (Array.from(n)[0] || 'С').toUpperCase();
}
const renameDlg = $('rename');
function openRename() {
  $('rename-input').value = storedName();
  renameDlg.showModal();
  $('rename-input').select();
}
$('rename-form').addEventListener('submit', () => {
  const v = $('rename-input').value.trim().slice(0, 24);
  if (v) localStorage.setItem(KEY_NAME, v); else localStorage.removeItem(KEY_NAME);
  applyName();
});
$('rename-cancel').addEventListener('click', () => renameDlg.close());

/* клавиатура на iOS: высота приложения = видимая область */
const vv = window.visualViewport;
if (vv) {
  const syncHeight = () => {
    document.documentElement.style.setProperty('--app-h', Math.round(vv.height) + 'px');
    window.scrollTo(0, 0);
    if (st.chatOpen && st.stick) toBottom();
  };
  vv.addEventListener('resize', syncHeight);
  vv.addEventListener('scroll', () => window.scrollTo(0, 0));
}

/* сеть и видимость */
function updateNet() { $('netbar').hidden = navigator.onLine; }
window.addEventListener('online', updateNet);
window.addEventListener('offline', updateNet);
document.addEventListener('visibilitychange', () => {
  if (canRead()) markReceived(st.pairId, st.side, st.msgs, true);
});

/* ---------- старт ---------- */
async function boot() {
  if ('serviceWorker' in navigator) navigator.serviceWorker.register('sw.js').catch(() => {});
  const code = saved.code;
  if (!code) { showAuth(); return; }
  showSplash();
  try {
    await enter(code, 'resume');
  } catch (e) {
    // «нет связи» код НЕ стирает; стираем только когда сервер сказал, что пары нет или она занята
    if (e instanceof PairError && (e.kind === 'bad' || e.kind === 'busy')) {
      saved.clear();
      showAuth('auth-start', e.kind === 'busy' ? 'Код занят двумя' : 'Код больше не подходит. Введи его снова.');
    } else showSplashError();
  }
}
boot();
