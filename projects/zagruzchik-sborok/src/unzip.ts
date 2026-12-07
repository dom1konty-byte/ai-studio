import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { unzipSync } from "fflate";
import { ArchiveTooBigError, NotFoundError, TooBigError } from "./errors.js";

export const TG_LIMIT = 50 * 1024 * 1024;
export const MAX_TOTAL = 500 * 1024 * 1024;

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
  return clean.toLowerCase().endsWith(ext) && clean.length > ext.length ? clean : `build${ext}`;
}

/**
 * Достаёт из zip один файл нужного расширения (самый большой) во временную папку.
 * Пути из архива не используются: пишем только basename. Нет файла → NotFoundError,
 * больше лимита → TooBigError (до распаковки, по заявленному размеру).
 */
export async function extractBuild(
  zip: Uint8Array,
  ext: ".apk" | ".ipa",
  actionsUrl: string,
  opts: UnzipOptions = {},
): Promise<Extracted> {
  const maxFile = opts.maxFileBytes ?? TG_LIMIT;
  const maxTotal = opts.maxTotalBytes ?? MAX_TOTAL;

  let total = 0;
  const candidates: { name: string; size: number }[] = [];
  try {
    unzipSync(zip, {
      filter: (f) => {
        total += f.originalSize;
        if (!f.name.endsWith("/") && f.name.toLowerCase().endsWith(ext)) {
          candidates.push({ name: f.name, size: f.originalSize });
        }
        return false;
      },
    });
  } catch {
    throw new NotFoundError(actionsUrl, "Архив артефакта повреждён");
  }
  if (total > maxTotal) throw new ArchiveTooBigError(total);
  if (!candidates.length) throw new NotFoundError(actionsUrl, `В артефакте нет ${ext}`);
  const best = candidates.reduce((a, b) => (b.size > a.size ? b : a));
  if (best.size > maxFile) throw new TooBigError(best.size);

  let data: Uint8Array | undefined;
  try {
    const files = unzipSync(zip, { filter: (f) => f.name === best.name });
    data = files[best.name];
  } catch {
    throw new NotFoundError(actionsUrl, "Архив артефакта повреждён");
  }
  if (!data) throw new NotFoundError(actionsUrl, `В артефакте нет ${ext}`);
  if (data.length > maxFile) throw new TooBigError(data.length);

  const dir = await mkdtemp(join(opts.tmpRoot ?? tmpdir(), "zs-"));
  const dispose = () => rm(dir, { recursive: true, force: true });
  try {
    const name = safeName(best.name, ext);
    const path = join(dir, name);
    await writeFile(path, data, { mode: 0o600 });
    return { path, name, size: data.length, dispose };
  } catch (e) {
    await dispose();
    throw e;
  }
}
