// Фото: проверка → загрузка в Storage (оригинал) с прогрессом → сообщение.
import { ref, uploadBytesResumable, getDownloadURL } from '../vendor/firebase.js';
import { storage } from './firebase.js';
import { newMessageId, sendImageMessage } from './chat.js';

export const MAX_BYTES = 10 * 1024 * 1024;
const TYPES = /^image\/(jpeg|png|webp|gif|heic|heif|avif)$/;

/** Возвращает текст ошибки или null. */
export function checkFile(file) {
  if (!file) return 'Файл не выбран';
  if (!TYPES.test(file.type)) return 'Нужна картинка: JPG, PNG, WebP, GIF, HEIC или AVIF';
  if (file.size > MAX_BYTES) return 'Файл больше 10 МБ';
  return null;
}

const urlCache = new Map();
/** Ссылка на оригинал; кешируется на время сессии. */
export function imageUrl(path) {
  if (!urlCache.has(path)) {
    const p = getDownloadURL(ref(storage, path)).catch((e) => { urlCache.delete(path); throw e; });
    urlCache.set(path, p);
  }
  return urlCache.get(path);
}

/** Локальные превью своих фото (blob:), чтобы не качать только что отправленное. */
export const localPreview = new Map();

/**
 * Загрузки: id -> { id, file, blobUrl, progress, state: 'uploading'|'failed', error, uploaded, task }
 * onChange() вызывается при любом изменении.
 */
export const uploads = new Map();

export function startUpload(pairId, side, file, onChange) {
  const id = newMessageId(pairId);
  const blobUrl = URL.createObjectURL(file);
  const item = { id, file, blobUrl, progress: 0, state: 'uploading', error: '', uploaded: false, task: null };
  uploads.set(id, item);
  localPreview.set(id, blobUrl);
  run(pairId, side, item, onChange);
  onChange();
  return item;
}

export function retryUpload(pairId, side, id, onChange) {
  const item = uploads.get(id);
  if (!item || item.state !== 'failed') return;
  item.state = 'uploading';
  item.error = '';
  item.progress = item.uploaded ? 100 : 0;
  run(pairId, side, item, onChange);
  onChange();
}

export function cancelUpload(id, onChange) {
  const item = uploads.get(id);
  if (!item) return;
  if (item.task) item.task.cancel();
  uploads.delete(id);
  localPreview.delete(id);
  URL.revokeObjectURL(item.blobUrl);
  onChange();
}

function run(pairId, side, item, onChange) {
  const path = `pairs/${pairId}/images/${item.id}`;
  const fail = (msg) => { item.state = 'failed'; item.error = msg; item.task = null; onChange(); };
  const finish = () => {
    // Сообщение сразу видно локально; офлайн запись уйдёт позже, поэтому не ждём сервер.
    sendImageMessage(pairId, side, item.id, path).catch(() => fail('Не отправилось. Повторить'));
    uploads.delete(item.id);
    onChange();
  };
  if (item.uploaded) { finish(); return; }
  const task = uploadBytesResumable(ref(storage, path), item.file, { contentType: item.file.type });
  item.task = task;
  task.on('state_changed', (s) => {
    item.progress = Math.round((s.bytesTransferred / s.totalBytes) * 100);
    onChange();
  }, (e) => {
    if (e && e.code === 'storage/canceled') return;
    fail('Не отправилось. Повторить');
  }, () => { item.uploaded = true; item.task = null; finish(); });
}
