// Код пары: генерация, нормализация, хеш; вход, создание, занятие слота, сброс второго.
import { doc, getDoc, setDoc, updateDoc, onSnapshot, runTransaction, serverTimestamp } from '../vendor/firebase.js';
import { db, ensureUser } from './firebase.js';

const ALPHABET = '23456789ABCDEFGHJKMNPQRSTUVWXYZ'; // без 0/O/1/I/L
const CODE_LEN = 12;
const KEY_CODE = 'dmr.code';
const KEY_SIDE = 'dmr.side';

export class PairError extends Error {
  constructor(kind) { super(kind); this.kind = kind; } // 'bad' | 'busy' | 'net'
}

export function generateCode() {
  const limit = 256 - (256 % ALPHABET.length); // отбрасываем хвост, чтобы не было перекоса
  let out = '';
  while (out.length < CODE_LEN) {
    const buf = crypto.getRandomValues(new Uint8Array(32));
    for (const b of buf) {
      if (b < limit && out.length < CODE_LEN) out += ALPHABET[b % ALPHABET.length];
    }
  }
  return out;
}

export function normalizeCode(raw) {
  return String(raw).toUpperCase().replace(/[^A-Z0-9]/g, '');
}

/** XXXX-XXXX-XXXX; работает и для неполного ввода (маска). */
export function formatCode(raw) {
  return normalizeCode(raw).slice(0, CODE_LEN).replace(/(.{4})(?=.)/g, '$1-');
}

export const isCompleteCode = (raw) => normalizeCode(raw).length === CODE_LEN;

export async function pairIdFor(code) {
  const data = new TextEncoder().encode('dmrchat:v1:' + normalizeCode(code));
  const hash = await crypto.subtle.digest('SHA-256', data);
  return [...new Uint8Array(hash)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

export const saved = {
  get code() { return localStorage.getItem(KEY_CODE); },
  get side() { return localStorage.getItem(KEY_SIDE); },
  set(code, side) { localStorage.setItem(KEY_CODE, code); localStorage.setItem(KEY_SIDE, side); },
  clear() { localStorage.removeItem(KEY_CODE); localStorage.removeItem(KEY_SIDE); },
};

function mapError(e) {
  if (e instanceof PairError) return e;
  if (e && e.code === 'permission-denied') return new PairError('busy');
  return new PairError('net');
}

/**
 * mode: 'create' — создать пару; 'join' — ввод кода (пары нет -> «неверный код»);
 * 'resume' — повторный вход с сохранённым кодом.
 * Возвращает { id, side }.
 */
export async function enterPair(code, mode) {
  const norm = normalizeCode(code);
  const id = await pairIdFor(norm);
  const ref = doc(db, 'pairs', id);
  let uid;
  try { uid = await ensureUser(); } catch (e) {
    if (mode === 'resume' && saved.side) return { id, side: saved.side };
    throw new PairError('net');
  }

  let snap;
  try {
    snap = await getDoc(ref);
  } catch (e) {
    if (mode === 'resume' && saved.side && e && e.code === 'unavailable') return { id, side: saved.side };
    throw mapError(e);
  }

  if (!snap.exists()) {
    if (mode !== 'create') throw new PairError('bad');
    try {
      await setDoc(ref, { a: uid, b: null, createdAt: serverTimestamp() });
    } catch (e) { throw mapError(e); }
    saved.set(norm, 'a');
    return { id, side: 'a' };
  }

  const data = snap.data();
  let side = data.a === uid ? 'a' : data.b === uid ? 'b' : null;
  if (!side) {
    try {
      side = await runTransaction(db, async (tx) => {
        const cur = (await tx.get(ref)).data();
        if (cur.a === uid) return 'a';
        if (cur.b === uid) return 'b';
        if (cur.a == null) { tx.update(ref, { a: uid }); return 'a'; }
        if (cur.b == null) { tx.update(ref, { b: uid }); return 'b'; }
        throw new PairError('busy');
      });
    } catch (e) { throw mapError(e); }
  }
  saved.set(norm, side);
  return { id, side };
}

/** Освободить слот второго участника (он очистил браузер и получил новый uid). */
export async function resetOther(pairId, mySide) {
  await updateDoc(doc(db, 'pairs', pairId), mySide === 'a' ? { b: null } : { a: null });
}

/** Следит за документом пары: cb(data|null, fromCache). null — документа нет / доступ закрыт. */
export function watchPair(pairId, cb) {
  return onSnapshot(doc(db, 'pairs', pairId), { includeMetadataChanges: true }, (snap) => {
    const d = snap.exists() ? snap.data() : null;
    cb(d ? { a: d.a ?? null, b: d.b ?? null } : null, snap.metadata.fromCache);
  }, () => cb(null, false));
}
