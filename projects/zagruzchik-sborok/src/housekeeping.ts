import { closeSync, openSync, readSync, readdirSync, rmSync, statSync, writeFileSync, fstatSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

/** Удаляет старые временные папки zs-* (остатки после падений). */
export function cleanTmp(root = tmpdir()): number {
  let n = 0;
  try {
    for (const name of readdirSync(root)) {
      if (!name.startsWith("zs-")) continue;
      try {
        rmSync(join(root, name), { recursive: true, force: true });
        n++;
      } catch { /* занято — пропускаем */ }
    }
  } catch { /* нет доступа к папке */ }
  return n;
}

/** Если журнал больше maxBytes — оставляет только последние keepBytes. */
export function trimLog(path: string, maxBytes = 5 * 1024 * 1024, keepBytes = 1024 * 1024): boolean {
  try {
    if (statSync(path).size <= maxBytes) return false;
    const fd = openSync(path, "r");
    try {
      const size = fstatSync(fd).size;
      const buf = Buffer.alloc(Math.min(keepBytes, size));
      readSync(fd, buf, 0, buf.length, size - buf.length);
      closeSync(fd);
      writeFileSync(path, buf);
    } catch (e) {
      try { closeSync(fd); } catch { /* уже закрыт */ }
      throw e;
    }
    return true;
  } catch {
    return false;
  }
}
