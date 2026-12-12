// Рендер. Любой текст из данных — только через textContent (никакого innerHTML).
import { localPreview, imageUrl } from './photos.js';

export const $ = (id) => document.getElementById(id);

const SVG_NS = 'http://www.w3.org/2000/svg';
export function icon(name, cls = 'ico') {
  const svg = document.createElementNS(SVG_NS, 'svg');
  svg.setAttribute('class', cls);
  svg.setAttribute('aria-hidden', 'true');
  const use = document.createElementNS(SVG_NS, 'use');
  use.setAttribute('href', '#i-' + name);
  svg.appendChild(use);
  return svg;
}

function h(tag, cls, text) {
  const e = document.createElement(tag);
  if (cls) e.className = cls;
  if (text != null) e.textContent = text;
  return e;
}

const pad = (n) => String(n).padStart(2, '0');
export const fmtTime = (t) => { const d = new Date(t); return pad(d.getHours()) + ':' + pad(d.getMinutes()); };
const dayKey = (t) => { const d = new Date(t); return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`; };
export function dayLabel(t) {
  const d = new Date(t);
  const now = new Date();
  const diff = Math.round((new Date(now.getFullYear(), now.getMonth(), now.getDate()) - new Date(d.getFullYear(), d.getMonth(), d.getDate())) / 864e5);
  if (diff === 0) return 'Сегодня';
  if (diff === 1) return 'Вчера';
  const opts = { day: 'numeric', month: 'long' };
  if (d.getFullYear() !== now.getFullYear()) opts.year = 'numeric';
  return d.toLocaleDateString('ru-RU', opts);
}

export function lastSeenText(t) {
  const same = dayKey(t) === dayKey(Date.now());
  return 'был(а) ' + (same ? 'в ' + fmtTime(t) : dayLabel(t).toLowerCase() + ' в ' + fmtTime(t));
}

/** Из сообщений и локальных элементов собирает записи ленты с днями и группировкой. */
export function buildEntries(msgs, mySide, uploads, failedTexts, flags) {
  const out = [];
  if (flags.loading) {
    out.push(flags.error ? { kind: 'err', key: 'err' } : { kind: 'skel', key: 'skel' });
    return out;
  }
  if (flags.hasMore) out.push({ kind: 'more', key: 'more' });
  let prevDay = null;
  const items = msgs.map((m) => ({ kind: 'msg', key: 'm:' + m.id, side: m.side, at: m.createdAt, data: m }));
  const now = Date.now();
  const shown = new Set(msgs.map((m) => m.id));
  // Загрузка, чьё сообщение уже в ленте (ждёт подтверждения сервера), не дублируется.
  for (const u of uploads.values()) if (!shown.has(u.id)) items.push({ kind: 'upload', key: 'u:' + u.id, side: mySide, at: now, data: u });
  for (const [id, text] of failedTexts) items.push({ kind: 'ftext', key: 'f:' + id, side: mySide, at: now, data: { id, text } });
  items.forEach((it, i) => {
    const dk = dayKey(it.at);
    if (dk !== prevDay) { out.push({ kind: 'day', key: 'day:' + dk, label: dayLabel(it.at) }); prevDay = dk; }
    const prev = out[out.length - 1];
    it.same = !!prev && prev.kind !== 'day' && prev.kind !== 'more' && prev.side === it.side;
    out.push(it);
  });
  // «last» — последний в группе (для хвостика)
  out.forEach((it, i) => {
    if (!it.side) return;
    const next = out[i + 1];
    it.last = !(next && next.side === it.side && next.kind !== 'day');
  });
  return out;
}

const nodes = new Map();

export function renderFeed(feed, entries, mySide, hd) {
  const keep = new Set();
  entries.forEach((en, i) => {
    keep.add(en.key);
    let el = nodes.get(en.key);
    if (!el) {
      el = create(en, mySide, hd);
      nodes.set(en.key, el);
      if (hd.animate && en.kind === 'msg' && !(hd.skipFresh && hd.skipFresh.has(en.data.id))) el.classList.add('fresh');
    } else {
      update(en, el, mySide);
    }
    if (en.side) {
      el.classList.toggle('same', !!en.same);
      el.classList.toggle('last', !!en.last);
    }
    if (feed.children[i] !== el) feed.insertBefore(el, feed.children[i] || null);
  });
  for (const [k, el] of nodes) {
    if (!keep.has(k)) { el.remove(); nodes.delete(k); }
  }
}

export function resetFeed(feed) {
  nodes.clear();
  feed.replaceChildren();
}

function create(en, mySide, hd) {
  switch (en.kind) {
    case 'skel': {
      const w = h('div'); w.setAttribute('aria-hidden', 'true');
      w.append(h('div', 'skel'), h('div', 'skel'), h('div', 'skel'));
      return w;
    }
    case 'err': {
      const w = h('div', 'feed-err');
      w.setAttribute('role', 'alert');
      const b = h('button', 'btn btn--ghost', 'Повторить');
      b.type = 'button';
      b.addEventListener('click', hd.onRetryFeed);
      w.append(h('p', null, 'Не удалось загрузить сообщения'), b);
      return w;
    }
    case 'more': {
      const b = h('button', 'btn btn--ghost more', 'Показать ещё');
      b.type = 'button';
      b.addEventListener('click', hd.onMore);
      return b;
    }
    case 'day': return h('p', 'day', en.label);
    case 'msg': return msgEl(en.data, mySide, hd);
    case 'upload': return uploadEl(en.data, hd);
    case 'ftext': return failedTextEl(en.data, hd);
    default: return h('div');
  }
}

function update(en, el, mySide) {
  if (en.kind === 'day') { el.textContent = en.label; return; }
  if (en.kind === 'msg') fillMeta(el.querySelector('.meta'), en.data, mySide);
  if (en.kind === 'upload') updateUpload(el, en.data);
}

function ticks(m) {
  const t = h('span', 'ticks');
  t.setAttribute('role', 'img');
  if (m.pending) { t.append(icon('clock')); t.setAttribute('aria-label', 'отправляется'); }
  else if (m.readAt) { t.textContent = '✓✓'; t.classList.add('read'); t.setAttribute('aria-label', 'прочитано'); }
  else if (m.deliveredAt) { t.textContent = '✓✓'; t.setAttribute('aria-label', 'доставлено'); }
  else { t.textContent = '✓'; t.setAttribute('aria-label', 'отправлено'); }
  return t;
}

function fillMeta(meta, m, mySide) {
  const time = h('span', 'time', fmtTime(m.createdAt));
  const parts = [time];
  if (m.side === mySide) parts.push(ticks(m));
  meta.replaceChildren(...parts);
}

function msgEl(m, mySide, hd) {
  const row = h('div', 'msg ' + (m.side === mySide ? 'mine' : 'theirs'));
  const bubble = h('div', 'bubble');
  if (m.type === 'image') {
    bubble.classList.add('bubble--photo');
    const btn = h('button', 'photo');
    btn.type = 'button';
    btn.setAttribute('aria-label', 'Открыть фото');
    const img = document.createElement('img');
    img.alt = 'Фото';
    img.decoding = 'async';
    img.loading = 'lazy';
    img.addEventListener('load', () => { btn.classList.add('is-loaded'); hd.onImgLoad(); });
    const local = localPreview.get(m.id);
    if (local) img.src = local;
    else imageUrl(m.imagePath).then((u) => { img.src = u; }).catch(() => { btn.append(h('span', 'fail', 'Фото не загрузилось')); });
    btn.append(img);
    btn.addEventListener('click', () => hd.onOpenPhoto(m));
    bubble.append(btn);
    if (m.text) bubble.append(h('p', 'text', m.text));
  } else {
    bubble.append(h('p', 'text', m.text));
  }
  const meta = h('div', 'meta');
  fillMeta(meta, m, mySide);
  bubble.append(meta);
  row.append(bubble);
  return row;
}

function failedTextEl({ id, text }, hd) {
  const row = h('div', 'msg mine');
  const bubble = h('div', 'bubble');
  bubble.append(h('p', 'text', text));
  const f = h('button', 'fail');
  f.type = 'button';
  f.append(h('b', null, '!'), document.createTextNode('Не отправлено, нажми, чтобы повторить'));
  f.addEventListener('click', () => hd.onRetryText(id));
  bubble.append(f);
  row.append(bubble);
  return row;
}

function uploadEl(u, hd) {
  const row = h('div', 'msg mine');
  const bubble = h('div', 'bubble bubble--photo');
  const box = h('div', 'photo photo--wait');
  const img = document.createElement('img');
  img.alt = 'Отправляемое фото';
  img.src = u.blobUrl;
  img.addEventListener('load', () => { box.classList.add('is-loaded'); hd.onImgLoad(); });
  const ring = h('div', 'ring');
  const dial = h('div', 'ring__dial');
  dial.append(h('span', null, '0%'));
  ring.append(dial);
  const x = h('button', 'icon-btn ring__x');
  x.type = 'button';
  x.setAttribute('aria-label', 'Отменить отправку');
  x.append(icon('close'));
  x.addEventListener('click', () => hd.onCancelUpload(u.id));
  const fail = h('button', 'fail fail--photo');
  fail.type = 'button';
  fail.hidden = true;
  fail.addEventListener('click', () => hd.onRetryUpload(u.id));
  box.append(img, ring, x, fail);
  bubble.append(box);
  row.append(bubble);
  updateUpload(row, u);
  return row;
}

function updateUpload(row, u) {
  const dial = row.querySelector('.ring__dial');
  const fail = row.querySelector('.fail');
  const failed = u.state === 'failed';
  row.querySelector('.ring').hidden = failed;
  row.querySelector('.ring__x').hidden = failed;
  fail.hidden = !failed;
  if (failed) {
    fail.replaceChildren(h('b', null, '!'), document.createTextNode(u.error || 'Не отправилось. Повторить'));
  } else {
    dial.style.setProperty('--p', u.progress);
    dial.firstChild.textContent = u.progress + '%';
  }
}
