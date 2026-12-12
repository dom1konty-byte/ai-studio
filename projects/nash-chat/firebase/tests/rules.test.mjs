// Тесты правил Firestore и Storage (эмуляторы). Запуск: npm test
import { describe, it, before, after, beforeEach } from 'node:test';
import { readFileSync } from 'node:fs';
import {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} from '@firebase/rules-unit-testing';
import {
  doc, getDoc, getDocs, setDoc, updateDoc, deleteDoc, collection, serverTimestamp,
} from 'firebase/firestore';
import { ref, uploadBytes, getBytes, deleteObject } from 'firebase/storage';

const PAIR = 'a'.repeat(64);
const MSG = 'AbCdEfGhIjKlMnOpQrSt'; // 20 символов
const MSG2 = 'ZyXwVuTsRqPoNmLkJiHg';
let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-nash-chat',
    firestore: { rules: readFileSync('firebase/firestore.rules', 'utf8'), host: '127.0.0.1', port: 8080 },
    storage: { rules: readFileSync('firebase/storage.rules', 'utf8'), host: '127.0.0.1', port: 9199 },
  });
});
after(async () => { await env.cleanup(); });

// Пара: alice = a, bob = b (или b пустой).
async function seedPair({ a = 'alice', b = 'bob' } = {}) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'pairs', PAIR), { a, b, createdAt: new Date() });
  });
}
async function seedMessage(over = {}) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'pairs', PAIR, 'messages', MSG), {
      side: 'a', senderId: 'alice', type: 'text', text: 'привет', imagePath: null,
      createdAt: new Date(), deliveredAt: null, readAt: null, ...over,
    });
  });
}
const fs = (uid) => env.authenticatedContext(uid).firestore();
const st = (uid) => env.authenticatedContext(uid).storage();
const msgData = (over = {}) => ({
  side: 'a', senderId: 'alice', type: 'text', text: 'привет', imagePath: null,
  createdAt: serverTimestamp(), deliveredAt: null, readAt: null, ...over,
});
const msgRef = (db, id = MSG) => doc(db, 'pairs', PAIR, 'messages', id);
const pairRef = (db) => doc(db, 'pairs', PAIR);
const newPair = (over = {}) => ({ a: 'alice', b: null, createdAt: serverTimestamp(), ...over });

describe('pairs', () => {
  beforeEach(async () => { await env.clearFirestore(); });

  it('без входа ничего не читает и не создаёт', async () => {
    const db = env.unauthenticatedContext().firestore();
    await assertFails(getDoc(pairRef(db)));
    await assertFails(setDoc(pairRef(db), newPair()));
  });

  it('list пар запрещён', async () => {
    await seedPair();
    await assertFails(getDocs(collection(fs('alice'), 'pairs')));
  });

  it('get несуществующей пары разрешён (чтобы понять «создать»)', async () => {
    await assertSucceeds(getDoc(pairRef(fs('alice'))));
  });

  it('create: 64-hex ID, себя в a, b=null, время сервера', async () => {
    await assertSucceeds(setDoc(pairRef(fs('alice')), newPair()));
  });

  it('create: не-hex / короткий / заглавный ID отклонён', async () => {
    for (const id of ['short', 'g'.repeat(64), 'A'.repeat(64), 'a'.repeat(63)]) {
      await assertFails(setDoc(doc(fs('alice'), 'pairs', id), newPair()));
    }
  });

  it('create: чужой uid в a, занятый b, лишнее поле, клиентское время — отказ', async () => {
    await assertFails(setDoc(pairRef(fs('alice')), newPair({ a: 'bob' })));
    await assertFails(setDoc(pairRef(fs('alice')), newPair({ b: 'bob' })));
    await assertFails(setDoc(pairRef(fs('alice')), newPair({ x: 1 })));
    await assertFails(setDoc(pairRef(fs('alice')), newPair({ createdAt: new Date() })));
  });

  it('get: участник читает; чужой при полной паре — нет; при свободном слоте — да', async () => {
    await seedPair();
    await assertSucceeds(getDoc(pairRef(fs('alice'))));
    await assertSucceeds(getDoc(pairRef(fs('bob'))));
    await assertFails(getDoc(pairRef(fs('carol'))));
    await seedPair({ b: null });
    await assertSucceeds(getDoc(pairRef(fs('carol'))));
  });

  it('второй занимает свободный слот b', async () => {
    await seedPair({ b: null });
    await assertSucceeds(updateDoc(pairRef(fs('bob')), { b: 'bob' }));
  });

  it('третий не входит в полную пару', async () => {
    await seedPair();
    await assertFails(updateDoc(pairRef(fs('carol')), { b: 'carol' }));
    await assertFails(updateDoc(pairRef(fs('carol')), { a: 'carol' }));
  });

  it('нельзя занять оба слота одним uid', async () => {
    await seedPair({ b: null });
    await assertFails(updateDoc(pairRef(fs('alice')), { b: 'alice' }));
  });

  it('нельзя вписать за другого uid', async () => {
    await seedPair({ b: null });
    await assertFails(updateDoc(pairRef(fs('carol')), { b: 'bob' }));
  });

  it('нельзя менять createdAt и удалять пару', async () => {
    await seedPair({ b: null });
    await assertFails(updateDoc(pairRef(fs('alice')), { createdAt: serverTimestamp() }));
    await assertFails(deleteDoc(pairRef(fs('alice'))));
  });

  it('сброс второго → новый uid занимает слот', async () => {
    await seedPair();
    await assertSucceeds(updateDoc(pairRef(fs('alice')), { b: null }));
    await assertSucceeds(updateDoc(pairRef(fs('bob2')), { b: 'bob2' }));
  });

  it('сброс: чужой не может освободить слот; нельзя обнулить свой слот', async () => {
    await seedPair();
    await assertFails(updateDoc(pairRef(fs('carol')), { b: null }));
    await assertFails(updateDoc(pairRef(fs('alice')), { a: null }));
  });

  it('b может сбросить a и новый uid занимает слот a', async () => {
    await seedPair();
    await assertSucceeds(updateDoc(pairRef(fs('bob')), { a: null }));
    await assertSucceeds(updateDoc(pairRef(fs('alice2')), { a: 'alice2' }));
  });
});

describe('messages', () => {
  beforeEach(async () => { await env.clearFirestore(); await seedPair(); });

  it('участники читают, чужой и аноним — нет', async () => {
    await seedMessage();
    await assertSucceeds(getDoc(msgRef(fs('alice'))));
    await assertSucceeds(getDoc(msgRef(fs('bob'))));
    await assertFails(getDoc(msgRef(fs('carol'))));
    await assertFails(getDoc(msgRef(env.unauthenticatedContext().firestore())));
    await assertFails(getDocs(collection(fs('carol'), 'pairs', PAIR, 'messages')));
    await assertSucceeds(getDocs(collection(fs('alice'), 'pairs', PAIR, 'messages')));
  });

  it('участник отправляет текст со своего слота', async () => {
    await assertSucceeds(setDoc(msgRef(fs('alice')), msgData()));
    await assertSucceeds(setDoc(msgRef(fs('bob'), MSG2), msgData({ side: 'b', senderId: 'bob' })));
  });

  it('чужой (не участник) не пишет', async () => {
    await assertFails(setDoc(msgRef(fs('carol')), msgData({ senderId: 'carol' })));
  });

  it('нельзя подделать side', async () => {
    await assertFails(setDoc(msgRef(fs('alice')), msgData({ side: 'b' })));
  });

  it('нельзя подделать senderId', async () => {
    await assertFails(setDoc(msgRef(fs('alice')), msgData({ senderId: 'bob' })));
  });

  it('нельзя подделать createdAt', async () => {
    await assertFails(setDoc(msgRef(fs('alice')), msgData({ createdAt: new Date('2000-01-01') })));
  });

  it('нельзя создать сразу прочитанным/доставленным', async () => {
    await assertFails(setDoc(msgRef(fs('alice')), msgData({ readAt: serverTimestamp() })));
    await assertFails(setDoc(msgRef(fs('alice')), msgData({ deliveredAt: serverTimestamp() })));
  });

  it('текст > 4000 отклонён, 4000 — ок, пустой — отказ', async () => {
    await assertFails(setDoc(msgRef(fs('alice')), msgData({ text: 'x'.repeat(4001) })));
    await assertFails(setDoc(msgRef(fs('alice')), msgData({ text: '' })));
    await assertSucceeds(setDoc(msgRef(fs('alice')), msgData({ text: 'x'.repeat(4000) })));
  });

  it('лишнее поле / неверный type — отказ', async () => {
    await assertFails(setDoc(msgRef(fs('alice')), msgData({ extra: 1 })));
    await assertFails(setDoc(msgRef(fs('alice')), msgData({ type: 'video' })));
  });

  it('сообщение-фото: верный imagePath ок, чужой путь — отказ', async () => {
    const path = `pairs/${PAIR}/images/${MSG}`;
    await assertSucceeds(setDoc(msgRef(fs('alice')), msgData({ type: 'image', text: null, imagePath: path })));
    await assertFails(setDoc(msgRef(fs('alice'), MSG2), msgData({ type: 'image', text: null, imagePath: path })));
    await assertFails(setDoc(msgRef(fs('alice'), MSG2), msgData({ type: 'image', text: null, imagePath: null })));
  });

  it('получатель один раз ставит deliveredAt и readAt', async () => {
    await seedMessage();
    await assertSucceeds(updateDoc(msgRef(fs('bob')), { deliveredAt: serverTimestamp() }));
    await assertSucceeds(updateDoc(msgRef(fs('bob')), { readAt: serverTimestamp() }));
    await assertFails(updateDoc(msgRef(fs('bob')), { readAt: serverTimestamp() }));
    await assertFails(updateDoc(msgRef(fs('bob')), { deliveredAt: serverTimestamp() }));
  });

  it('получатель ставит оба сразу', async () => {
    await seedMessage();
    await assertSucceeds(updateDoc(msgRef(fs('bob')), { deliveredAt: serverTimestamp(), readAt: serverTimestamp() }));
  });

  it('получатель не меняет текст и другие поля', async () => {
    await seedMessage();
    await assertFails(updateDoc(msgRef(fs('bob')), { text: 'взлом' }));
    await assertFails(updateDoc(msgRef(fs('bob')), { text: 'взлом', readAt: serverTimestamp() }));
    await assertFails(updateDoc(msgRef(fs('bob')), { side: 'b' }));
  });

  it('получатель не ставит клиентское время', async () => {
    await seedMessage();
    await assertFails(updateDoc(msgRef(fs('bob')), { readAt: new Date() }));
  });

  it('отправитель не ставит себе readAt/deliveredAt и не правит текст', async () => {
    await seedMessage();
    await assertFails(updateDoc(msgRef(fs('alice')), { readAt: serverTimestamp() }));
    await assertFails(updateDoc(msgRef(fs('alice')), { deliveredAt: serverTimestamp() }));
    await assertFails(updateDoc(msgRef(fs('alice')), { text: 'правка' }));
  });

  it('чужой не ставит отметки; удалять нельзя никому', async () => {
    await seedMessage();
    await assertFails(updateDoc(msgRef(fs('carol')), { readAt: serverTimestamp() }));
    await assertFails(deleteDoc(msgRef(fs('alice'))));
    await assertFails(deleteDoc(msgRef(fs('bob'))));
  });

  it('после сброса: новый uid в слоте b читает историю и пишет', async () => {
    await seedMessage();
    await assertSucceeds(updateDoc(pairRef(fs('alice')), { b: null }));
    await assertFails(getDoc(msgRef(fs('bob'))));
    await assertSucceeds(updateDoc(pairRef(fs('bob2')), { b: 'bob2' }));
    await assertSucceeds(getDoc(msgRef(fs('bob2'))));
    await assertSucceeds(setDoc(msgRef(fs('bob2'), MSG2), msgData({ side: 'b', senderId: 'bob2' })));
  });
});

describe('presence', () => {
  beforeEach(async () => { await env.clearFirestore(); await seedPair(); });
  const pr = (db, side) => doc(db, 'pairs', PAIR, 'presence', side);

  it('хозяин слота пишет lastSeen/typingAt', async () => {
    await assertSucceeds(setDoc(pr(fs('alice'), 'a'), { lastSeen: serverTimestamp(), typingAt: null }));
    await assertSucceeds(setDoc(pr(fs('alice'), 'a'), { lastSeen: serverTimestamp(), typingAt: serverTimestamp() }));
    await assertSucceeds(setDoc(pr(fs('bob'), 'b'), { lastSeen: serverTimestamp(), typingAt: null }));
  });

  it('чужой слот и посторонний — отказ', async () => {
    await assertFails(setDoc(pr(fs('alice'), 'b'), { lastSeen: serverTimestamp(), typingAt: null }));
    await assertFails(setDoc(pr(fs('carol'), 'a'), { lastSeen: serverTimestamp(), typingAt: null }));
    await assertFails(setDoc(pr(fs('alice'), 'c'), { lastSeen: serverTimestamp(), typingAt: null }));
  });

  it('клиентское время и лишние поля — отказ', async () => {
    await assertFails(setDoc(pr(fs('alice'), 'a'), { lastSeen: new Date(), typingAt: null }));
    await assertFails(setDoc(pr(fs('alice'), 'a'), { lastSeen: serverTimestamp(), typingAt: null, x: 1 }));
  });

  it('читают только участники', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(pr(ctx.firestore(), 'a'), { lastSeen: new Date(), typingAt: null });
    });
    await assertSucceeds(getDoc(pr(fs('bob'), 'a')));
    await assertSucceeds(getDoc(pr(fs('alice'), 'a')));
    await assertFails(getDoc(pr(fs('carol'), 'a')));
  });
});

describe('storage (фото)', () => {
  const path = (id = MSG) => `pairs/${PAIR}/images/${id}`;
  const png = () => new Uint8Array([137, 80, 78, 71]);
  beforeEach(async () => { await env.clearFirestore(); await env.clearStorage(); await seedPair(); });

  it('участник загружает и читает фото; второй читает', async () => {
    await assertSucceeds(uploadBytes(ref(st('alice'), path()), png(), { contentType: 'image/png' }));
    await assertSucceeds(getBytes(ref(st('alice'), path())));
    await assertSucceeds(getBytes(ref(st('bob'), path())));
  });

  it('чужой не читает и не загружает; без входа тоже', async () => {
    await assertSucceeds(uploadBytes(ref(st('alice'), path()), png(), { contentType: 'image/png' }));
    await assertFails(getBytes(ref(st('carol'), path())));
    await assertFails(uploadBytes(ref(st('carol'), path(MSG2)), png(), { contentType: 'image/png' }));
    const anon = env.unauthenticatedContext().storage();
    await assertFails(getBytes(ref(anon, path())));
    await assertFails(uploadBytes(ref(anon, path(MSG2)), png(), { contentType: 'image/png' }));
  });

  it('11 МБ — отказ, 10 МБ — ок', async () => {
    await assertFails(uploadBytes(ref(st('alice'), path()), new Uint8Array(11 * 1024 * 1024), { contentType: 'image/png' }));
    await assertSucceeds(uploadBytes(ref(st('alice'), path(MSG2)), new Uint8Array(10 * 1024 * 1024), { contentType: 'image/png' }));
  });

  it('text/plain, SVG, text/html — отказ', async () => {
    await assertFails(uploadBytes(ref(st('alice'), path()), png(), { contentType: 'text/plain' }));
    await assertFails(uploadBytes(ref(st('alice'), path()), png(), { contentType: 'image/svg+xml' }));
    await assertFails(uploadBytes(ref(st('alice'), path()), png(), { contentType: 'text/html' }));
  });

  // todo: эмулятор Storage не отличает перезапись (update) от создания и пропускает её;
  // в боевом Firebase перезапись = update, а `allow update: if false`. Проверить вручную после деплоя.
  it('перезапись существующего файла — отказ', { todo: 'ограничение эмулятора Storage' }, async () => {
    await assertSucceeds(uploadBytes(ref(st('alice'), path()), png(), { contentType: 'image/png' }));
    await assertFails(uploadBytes(ref(st('alice'), path()), png(), { contentType: 'image/jpeg' }));
    await assertFails(uploadBytes(ref(st('bob'), path()), png(), { contentType: 'image/jpeg' }));
  });

  it('удалить нельзя; неверное имя файла — отказ', async () => {
    await assertSucceeds(uploadBytes(ref(st('alice'), path()), png(), { contentType: 'image/png' }));
    await assertFails(deleteObject(ref(st('alice'), path())));
    await assertFails(uploadBytes(ref(st('alice'), path('short')), png(), { contentType: 'image/png' }));
  });
});
