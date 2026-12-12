// Единственное место, где настраивается Firebase. На localhost подключаются эмуляторы.
import {
  initializeApp, initializeAuth, indexedDBLocalPersistence, browserLocalPersistence,
  connectAuthEmulator, signInAnonymously, initializeFirestore, persistentLocalCache,
  persistentMultipleTabManager, connectFirestoreEmulator, terminate, clearIndexedDbPersistence, getStorage, connectStorageEmulator,
} from '../vendor/firebase.js';
import { firebaseConfig } from './firebase-config.js';

export const isLocal = ['localhost', '127.0.0.1'].includes(location.hostname);

const config = isLocal
  ? { ...firebaseConfig, apiKey: 'demo-key', projectId: 'demo-nash-chat', storageBucket: 'demo-nash-chat.appspot.com' }
  : firebaseConfig;

export const app = initializeApp(config);
export const auth = initializeAuth(app, { persistence: [indexedDBLocalPersistence, browserLocalPersistence] });
export const db = initializeFirestore(app, {
  localCache: persistentLocalCache({ tabManager: persistentMultipleTabManager() }),
});
export const storage = getStorage(app);

if (isLocal) {
  connectAuthEmulator(auth, 'http://127.0.0.1:9099', { disableWarnings: true });
  connectFirestoreEmulator(db, '127.0.0.1', 8080);
  connectStorageEmulator(storage, '127.0.0.1', 9199);
}

/** Возвращает uid анонимного пользователя, входя при необходимости. */
export async function ensureUser() {
  await auth.authStateReady();
  if (auth.currentUser) return auth.currentUser.uid;
  const cred = await signInAnonymously(auth);
  return cred.user.uid;
}

/** Остановить Firestore и стереть его локальный кеш (сообщения на этом устройстве). Анонимный вход (uid) не трогаем. */
export async function wipeLocalData() {
  try { await terminate(db); } catch (_) { /* уже остановлен */ }
  try { await clearIndexedDbPersistence(db); } catch (_) { /* открыта другая вкладка — кеш сотрётся позже */ }
}
