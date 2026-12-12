// «Онлайн» и «печатает…»: heartbeat и typing в pairs/{id}/presence/{a|b}.
import { doc, setDoc, onSnapshot, serverTimestamp } from '../vendor/firebase.js';
import { db } from './firebase.js';

const HEARTBEAT_MS = 25000;
const ONLINE_MS = 60000;
const TYPING_MS = 5000;
const TYPING_THROTTLE_MS = 3000;

const ref = (pairId, side) => doc(db, 'pairs', pairId, 'presence', side);

export function startHeartbeat(pairId, side) {
  const beat = () => {
    if (document.visibilityState !== 'visible') return;
    setDoc(ref(pairId, side), { lastSeen: serverTimestamp() }, { merge: true }).catch(() => {});
  };
  beat();
  const timer = setInterval(beat, HEARTBEAT_MS);
  const onVis = () => beat();
  document.addEventListener('visibilitychange', onVis);
  return () => { clearInterval(timer); document.removeEventListener('visibilitychange', onVis); };
}

let lastTypingWrite = 0;
let typingOn = false;

export function noteTyping(pairId, side) {
  const now = Date.now();
  if (now - lastTypingWrite < TYPING_THROTTLE_MS) return;
  lastTypingWrite = now;
  typingOn = true;
  setDoc(ref(pairId, side), { typingAt: serverTimestamp() }, { merge: true }).catch(() => {});
}

export function clearTyping(pairId, side) {
  if (!typingOn) return;
  typingOn = false;
  lastTypingWrite = 0;
  setDoc(ref(pairId, side), { typingAt: null }, { merge: true }).catch(() => {});
}

/** onChange({ online, typing, lastSeen }) — при каждом изменении и раз в 5 с (время идёт). */
export function watchPartner(pairId, partnerSide, onChange) {
  let data = null;
  const emit = () => {
    const now = Date.now();
    const lastSeen = data?.lastSeen ?? null;
    const typingAt = data?.typingAt ?? null;
    onChange({
      online: lastSeen != null && now - lastSeen < ONLINE_MS,
      typing: typingAt != null && now - typingAt < TYPING_MS,
      lastSeen,
    });
  };
  const toMs = (t) => (t && typeof t.toMillis === 'function' ? t.toMillis() : null);
  const unsub = onSnapshot(ref(pairId, partnerSide), (snap) => {
    const x = snap.exists() ? snap.data({ serverTimestamps: 'estimate' }) : null;
    data = x ? { lastSeen: toMs(x.lastSeen), typingAt: toMs(x.typingAt) } : null;
    emit();
  }, () => {});
  const timer = setInterval(emit, 3000);
  return () => { unsub(); clearInterval(timer); };
}
