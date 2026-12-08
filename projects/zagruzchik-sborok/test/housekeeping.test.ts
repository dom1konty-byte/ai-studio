import { existsSync, mkdirSync, mkdtempSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { cleanTmp, trimLog } from "../src/housekeeping.js";

describe("уборка при старте", () => {
  it("удаляет только zs-* во временной папке", () => {
    const root = mkdtempSync(join(tmpdir(), "hk-"));
    mkdirSync(join(root, "zs-old"));
    writeFileSync(join(root, "zs-old", "a.apk"), "x");
    mkdirSync(join(root, "other"));
    expect(cleanTmp(root)).toBe(1);
    expect(existsSync(join(root, "zs-old"))).toBe(false);
    expect(existsSync(join(root, "other"))).toBe(true);
  });

  it("журнал больше лимита обрезается до хвоста", () => {
    const root = mkdtempSync(join(tmpdir(), "hk-"));
    const f = join(root, "bot.log");
    writeFileSync(f, "a".repeat(5000) + "END");
    expect(trimLog(f, 1000, 100)).toBe(true);
    expect(statSync(f).size).toBe(100);
    expect(readFileSync(f, "utf8").endsWith("END")).toBe(true);
    expect(trimLog(f, 1000, 100)).toBe(false);
    expect(trimLog(join(root, "нет.log"))).toBe(false);
  });
});
