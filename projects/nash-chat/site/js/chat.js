// Сообщения: подписка, отправка текста, отметки «доставлено/прочитано».
import {
  collection, doc, onSnapshot, query, orderBy, limitToLast, setDoc, serverTimestamp, writeBatch,
} from '../vendor/firebase.js';
import { db, ensureUser } from './firebase.js';

export const MAX_TEXT = 4000;
const msgCol = (pairId) => collection(db, 'pairs', pairId, 'messages');

const ms = (t) => (t && typeof t.toMillis === 'function' ? t.toMillis() : null);

function toMsg(d) {
  const x = d.data({ serverTimestamps: 'estimate' });
  return {
    id: d.id,
    side: x.side,
    type: x.type,
    text: x.text,
    imagePath: x.imagePath,
    createdAt: ms(x.createdAt) ?? Date.now(),
    deliveredAt: ms(x.deliveredAt),
    readAt: ms(x.readAt),
    pending: d.metadata.hasPendingWrites,
  };
}

export function subscribeMessages(pairId, count, onData, onError) {
  // Просим на одно больше: лишнее (самое старое) значит «есть ещё», в ленту не попадает.
  const q = query(msgCol(pairId), orderBy('createdAt'), limitToLast(count + 1));
  return onSnapshot(q, { includeMetadataChanges: true }, (snap) => {
    const hasMore = snap.docs.length > count;
    const docs = hasMore ? snap.docs.slice(snap.docs.length - count) : snap.docs;
    onData(docs.map(toMsg), snap.metadata.fromCache, hasMore);
  }, onError);
}

export function newMessageId(pairId) {
  return doc(msgCol(pairId)).id;
}

/** Не ждёт сервера офлайн: сообщение сразу видно локально. Промис отклоняется при отказе правил. */
export async function sendText(pairId, side, text) {
  const uid = await ensureUser();
  const ref = doc(msgCol(pairId));
  return setDoc(ref, {
    side, senderId: uid, type: 'text', text, imagePath: null,
    createdAt: serverTimestamp(), deliveredAt: null, readAt: null,
  });
}

export async function sendImageMessage(pairId, side, id, imagePath) {
  const uid = await ensureUser();
  return setDoc(doc(msgCol(pairId), id), {
    side, senderId: uid, type: 'image', text: null, imagePath,
    createdAt: serverTimestamp(), deliveredAt: null, readAt: null,
  });
}

const inFlight = new Set();

/** Получатель отмечает чужие сообщения: доставлено, а если чат виден — ещё и прочитано. */
export async function markReceived(pairId, mySide, msgs, visible) {
  const jobs = [];
  for (const m of msgs) {
    if (m.side === mySide || m.pending) continue;
    const upd = {};
    if (m.deliveredAt == null) upd.deliveredAt = serverTimestamp();
    if (visible && m.readAt == null) upd.readAt = serverTimestamp();
    if (!Object.keys(upd).length) continue;
    const key = m.id + Object.keys(upd).join();
    if (inFlight.has(key)) continue;
    inFlight.add(key);
    jobs.push({ id: m.id, upd, key });
  }
  const parts = [];
  for (let i = 0; i < jobs.length; i += 10) parts.push(jobs.slice(i, i + 10));
  await Promise.allSettled(parts.map(async (part) => {
    const batch = writeBatch(db);
    for (const j of part) batch.update(doc(msgCol(pairId), j.id), j.upd);
    try { await batch.commit(); } catch (e) { part.forEach((j) => inFlight.delete(j.key)); }
  }));
}
