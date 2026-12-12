// Точка входа: экраны «вход» и «чат», связка модулей.
import { ensureUser } from './firebase.js';
import {
  PairError, generateCode, formatCode, isCompleteCode, enterPair, resetOther, watchPair, saved,
} from './pair.js';
import { subscribeMessages, sendText, markReceived } from './chat.js';
import { startHeartbeat, noteTyping, clearTyping, watchPartner } from './presence.js';
import {
  checkFile, imageUrl, uploads, startUpload, retryUpload, cancelUpload,
} from './photos.js';
import { $, buildEntries, renderFeed, resetFeed, lastSeenText } from './ui.js';

const PAGE = 100;
const st = {
  code: null, pairId: null, side: null,
  pairData: null, chatOpen: false,
  msgs: [], loaded: false, count: PAGE, hasMore: false,
  failedTexts: new Map(), seen: new Set(), unread: 0, stick: true,
  unsubs: [], pairUnsub: null,
};
const partnerOf = (s) => (s === 'a' ? 'b' : 'a');

/* ---------- экран входа ---------- */
const panels = ['auth-start', 'auth-show', 'auth-form'];
function showPanel(id) {
  for (const p of panels) $(p).hidden = p !== id;
  $('auth-note').textContent = '';
}
function showAuth(panel = 'auth-start', note = '') {
  $('chat').hidden = true;
  $('auth').hidden = false;
  showPanel(panel);
  $('auth-note').textContent = note;
}
function showWaiting() {
  $('chat').hidden = true;
  $('auth').hidden = false;
  showPanel('auth-show');
  $('code-out').textContent = formatCode(st.code);
}

const ERR_TEXT = { bad: 'Неверный код', busy: 'Код занят двумя', net: 'Нет связи. Попробуй ещё раз.' };
const errText = (e) => ERR_TEXT[e instanceof PairError ? e.kind : 'net'];

$('btn-create').addEventListener('click', async () => {
  const btn = $('btn-create');
  btn.disabled = true;
  try {
    const code = generateCode();
    const r = await enterPair(code, 'create');
    await begin(code, r);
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
    const r = await enterPair(input.value, 'join');
    await begin(input.value, r);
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
  st.code = code; st.pairId = id; st.side = side;
  const uid = await ensureUser();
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

function logout(note = '') {
  teardown();
  saved.clear();
  st.code = st.pairId = st.side = null;
  st.failedTexts.clear();
  for (const id of [...uploads.keys()]) cancelUpload(id, () => {});
  showAuth('auth-start', note);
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
  $('auth').hidden = true;
  $('chat').hidden = false;
  setStatus('', '');
  render();
  subscribeFeed();
  st.unsubs.push(startHeartbeat(st.pairId, st.side));
  st.unsubs.push(watchPartner(st.pairId, partnerOf(st.side), onPartner));
  updateNet();
  $('input').focus({ preventScroll: true });
}

function closeChat() {
  if (!st.chatOpen) return;
  st.chatOpen = false;
  st.unsubs.forEach((u) => u());
  st.unsubs = [];
  if (st.msgUnsub) { st.msgUnsub(); st.msgUnsub = null; }
  closeMenu();
}

function subscribeFeed() {
  if (st.msgUnsub) st.msgUnsub();
  st.msgUnsub = subscribeMessages(st.pairId, st.count, (msgs, fromCache, hasMore) => {
    const first = !st.loaded;
    // сервер ещё не ответил и кеш пуст — продолжаем показывать скелетон
    if (first && fromCache && msgs.length === 0 && navigator.onLine) return;
    st.loaded = true;
    st.hasMore = hasMore;
    const wasNear = first || nearBottom();
    const fresh = msgs.filter((m) => !st.seen.has(m.id));
    const newcomers = fresh.filter((m) => !first && m.side !== st.side);
    const mineNew = fresh.some((m) => !first && m.side === st.side);
    msgs.forEach((m) => st.seen.add(m.id));
    st.msgs = msgs;
    render(!first);
    if (wasNear || mineNew) toBottom();
    else if (newcomers.length) { st.unread += newcomers.length; updateJump(); }
    markReceived(st.pairId, st.side, msgs, canRead());
  }, () => {});
}

const canRead = () => st.chatOpen && document.visibilityState === 'visible';

function render(animate = false) {
  const entries = buildEntries(st.msgs, st.side, uploads, st.failedTexts, { loading: !st.loaded, hasMore: st.hasMore });
  renderFeed(feed, entries, st.side, handlers(animate));
  $('empty').hidden = !(st.loaded && !st.msgs.length && !uploads.size && !st.failedTexts.size);
}

function handlers(animate) {
  return {
    animate,
    onMore: () => { st.count += PAGE; subscribeFeed(); },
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
  input.focus({ preventScroll: true });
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
viewer.addEventListener('touchstart', (e) => { touchY = e.touches[0].clientY; }, { passive: true });
viewer.addEventListener('touchend', (e) => {
  if (touchY != null && e.changedTouches[0].clientY - touchY > 90) viewer.close();
  touchY = null;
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
    if (await confirmDialog('Выйти?', 'Код сотрётся с этого устройства. Чат останется, войти можно снова с тем же кодом.', 'Выйти')) logout();
  } else if (act === 'reset') {
    if (await confirmDialog('Сбросить второго?', 'Освободит место в паре. Нужно, если второй очистил браузер. Он введёт тот же код, и история останется.', 'Сбросить')) {
      try { await resetOther(st.pairId, st.side); } catch (_) { toast('Не получилось. Попробуй ещё раз.'); }
    }
  }
});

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
  try {
    const r = await enterPair(code, 'resume');
    await begin(code, r);
  } catch (e) {
    if (e instanceof PairError && e.kind === 'net') showAuth('auth-start', errText(e));
    else { saved.clear(); showAuth('auth-start', e.kind === 'busy' ? 'Код занят двумя' : 'Код больше не подходит. Введи его снова.'); }
  }
}
boot();
