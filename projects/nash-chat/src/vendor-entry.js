// Точка входа для сборки site/vendor/firebase.js (npm run vendor). Лежит вне site/, чтобы не публиковаться. Только нужные функции SDK.
export { initializeApp } from 'firebase/app';
export {
  initializeAuth, indexedDBLocalPersistence, browserLocalPersistence,
  connectAuthEmulator, signInAnonymously,
} from 'firebase/auth';
export {
  initializeFirestore, persistentLocalCache, persistentMultipleTabManager,
  connectFirestoreEmulator, terminate, clearIndexedDbPersistence, doc, collection, getDoc, setDoc, updateDoc, onSnapshot,
  query, orderBy, limitToLast, serverTimestamp, runTransaction, writeBatch,
} from 'firebase/firestore';
export {
  getStorage, connectStorageEmulator, ref, uploadBytesResumable, getDownloadURL,
} from 'firebase/storage';
