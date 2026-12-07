import { createWriteStream } from "node:fs";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { Transform } from "node:stream";
import { pipeline } from "node:stream/promises";
import yauzl from "yauzl";
import { ArchiveTooBigError, NotFoundError, TooBigError } from "./errors.js";

/** Лимит Bot API на отправку файла. */
export const TG_LIMIT = 50 * 1024 * 1024;
/** Наш лимит одного файла (через MTProto). */
export const MAX_FILE = 1024 * 1024 * 1024;
/** Суммарный распакованный размер архива. */
export const MAX_TOTAL = 2 * 1024 * 1024 * 1024;

export interface Extracted {
  path: string;
  name: string;
  size: number;
  dispose(): Promise<void>;
}

export interface UnzipOptions {
  maxFileBytes?: number;
  maxTotalBytes?: number;
  tmpRoot?: string;
}

/** Только безопасное имя файла: без путей и символов, недопустимых в Windows. */
export function safeName(entry: string, ext: string): string {
  const base = entry.split(/[\\/]/).pop() ?? "";
  const clean = base.replace(/[<>:"|?*\u0000-\u001f]/g, "_").replace(/^\.+/, "");
  if (/[. ]$/.test(clean)) return `build${ext}`;
  const stem = clean.slice(0, clean.length - ext.length);
  if (/^(con|prn|aux|nul|com[1-9]|lpt[1-9])$/i.test(stem.replace(/[. ]+$/, "").split(".")[0])) return `build${ext}`;
  return clean.toLowerCase().endsWith(ext) && clean.length > ext.length ? clean : `build${ext}`;
}

/** Пропускает не больше max байт; дальше — ошибка (заявленный размер в архиве может лгать). */
export function byteLimit(max: number, onExceed: (seen: number) => Error) {
  let seen = 0;
  return new Transform({
    transform(chunk: Buffer, _enc, cb) {
      seen += chunk.length;
      if (seen > max) cb(onExceed(seen));
      else cb(null, chunk);
    },
  });
}

const open = (src: string | Uint8Array): Promise<yauzl.ZipFile> =>
  new Promise((res, rej) => {
    const cb = (err: Error | null, zf?: yauzl.ZipFile) => (err || !zf ? rej(err ?? new Error("zip")) : res(zf));
    const o = { lazyEntries: true, autoClose: false, validateEntrySizes: true };
    if (typeof src === "string") yauzl.open(src, o, cb);
    else yauzl.fromBuffer(Buffer.from(src.buffer, src.byteOffset, src.byteLength), o, cb);
  });

const entries = (zf: yauzl.ZipFile): Promise<yauzl.Entry[]> =>
  new Promise((res, rej) => {
    const list: yauzl.Entry[] = [];
    zf.on("entry", (e: yauzl.Entry) => { list.push(e); zf.readEntry(); });
    zf.on("end", () => res(list));
    zf.on("error", rej);
    zf.readEntry();
  });

/**
 * Достаёт из zip (файл на диске или буфер) один файл нужного расширения (самый большой)
 * во временную папку zs-*, потоково. Пути из архива не используются: пишем только basename.
 * Нет файла → NotFoundError; больше лимита → TooBigError; распаковка больше суммарного
 * лимита → ArchiveTooBigError. Лимиты проверяются и по заявленным размерам, и по фактическим байтам.
 */
export async function extractBuild(
  src: string | Uint8Array,
  ext: ".apk" | ".ipa",
  actionsUrl: string,
  opts: UnzipOptions = {},
): Promise<Extracted> {
  const maxFile = opts.maxFileBytes ?? MAX_FILE;
  const maxTotal = opts.maxTotalBytes ?? MAX_TOTAL;
  const broken = () => new NotFoundError(actionsUrl, "Архив артефакта повреждён");

  let zf: yauzl.ZipFile;
  try {
    zf = await open(src);
  } catch {
    throw broken();
  }
  try {
    let list: yauzl.Entry[];
    try {
      list = await entries(zf);
    } catch {
      throw broken();
    }
    const total = list.reduce((n, e) => n + e.uncompressedSize, 0);
    if (total > maxTotal) throw new ArchiveTooBigError(total);
    const cands = list.filter((e) => !e.fileName.endsWith("/") && e.fileName.toLowerCase().endsWith(ext));
    if (!cands.length) throw new NotFoundError(actionsUrl, `В артефакте нет ${ext}`);
    const best = cands.reduce((a, b) => (b.uncompressedSize > a.uncompressedSize ? b : a));
    if (best.uncompressedSize > maxFile) throw new TooBigError(best.uncompressedSize);

    const dir = await mkdtemp(join(opts.tmpRoot ?? tmpdir(), "zs-"));
    const dispose = () => rm(dir, { recursive: true, force: true });
    try {
      let rs: NodeJS.ReadableStream;
      try {
        rs = await new Promise<NodeJS.ReadableStream>((res, rej) =>
          zf.openReadStream(best, (err, s) => (err || !s ? rej(err ?? new Error("zip")) : res(s))),
        );
      } catch {
        throw broken();
      }
      const name = safeName(best.fileName, ext);
      const path = join(dir, name);
      try {
        await pipeline(rs, byteLimit(maxFile, (n) => new TooBigError(n)), createWriteStream(path, { mode: 0o600 }));
      } catch (e) {
        if (e instanceof TooBigError) throw e;
        throw broken();
      }
      return { path, name, size: best.uncompressedSize, dispose };
    } catch (e) {
      await dispose();
      throw e;
    }
  } finally {
    zf.close();
  }
}
