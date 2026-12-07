import { describe, expect, it } from "vitest";
import { isApiHash, isApiId, isBotToken, isTelegramId, loadConfig, patchConfig, validateConfig } from "../src/config.js";
import { errText, maskToken, redact, registerSecrets } from "../src/redact.js";
import { config, studioSrc } from "./helpers.js";
import { mkdtempSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";

describe("токены", () => {
  it("maskToken показывает только последние 4 символа", () => {
    expect(maskToken("github_pat_SECRETSECRET1234")).toBe("…1234");
    expect(maskToken("ab")).toBe("…");
  });

  it("redact вырезает известные токены и шаблоны", () => {
    registerSecrets([studioSrc.token, config.botToken]);
    const s = redact(`fail ${studioSrc.token} url /bot${config.botToken}/getMe ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789`);
    expect(s).not.toContain("SECRETSECRET");
    expect(s).not.toContain("ABCDEF-fake");
    expect(s).not.toContain("ghp_ABC");
    expect(s).toContain("…1234");
  });

  it("errText не выдаёт токен из текста ошибки", () => {
    registerSecrets([studioSrc.token]);
    expect(errText(new Error(`boom ${studioSrc.token}`))).not.toContain(studioSrc.token);
  });
});

describe("секреты MTProto", () => {
  const hash = "0123456789abcdef0123456789abcdef";
  const session = "1" + "AbCdEf0123+/".repeat(30);
  it("redact маскирует apiHash и session (и известные, и по шаблону)", () => {
    const out = redact(`fail ${hash} and ${session}`);
    expect(out).not.toContain(hash);
    expect(out).not.toContain(session);
    registerSecrets(["customhashvalue123", "customsessionvalue456"]);
    const o2 = redact("x customhashvalue123 customsessionvalue456");
    expect(o2).toBe("x …e123 …e456");
  });
  it("config: apiId/apiHash/session читаются, неверный apiId — ошибка без секретов", () => {
    const c = validateConfig({ ...config, apiId: "12345", apiHash: hash, mtprotoSession: "s" });
    expect(c).toMatchObject({ apiId: 12345, apiHash: hash, mtprotoSession: "s" });
    expect(validateConfig(config).apiId).toBeUndefined();
    expect(() => validateConfig({ ...config, apiId: "abc", apiHash: hash })).toThrow(/apiId/);
  });
  it("patchConfig дописывает поля и не трогает остальное; isApiHash/isApiId", () => {
    const dir = mkdtempSync(join(tmpdir(), "zs-cfg-"));
    const p = join(dir, "config.json");
    writeFileSync(p, JSON.stringify(config));
    patchConfig({ apiId: 777, apiHash: hash }, p);
    const c = loadConfig(p);
    expect(c.ownerId).toBe(42);
    expect(c.apiId).toBe(777);
    expect(c.sources).toHaveLength(2);
    expect(isApiHash(hash)).toBe(true);
    expect(isApiHash("zzz")).toBe(false);
    expect(isApiId("12345")).toBe(true);
    expect(isApiId("12a")).toBe(false);
  });
});

describe("config", () => {
  it("валидный конфиг проходит", () => {
    expect(validateConfig(config).sources).toHaveLength(2);
  });
  it("ошибки без значений токенов", () => {
    expect(() => validateConfig({ ...config, ownerId: "abc" })).toThrow(/ownerId/);
    expect(() => validateConfig({ ...config, sources: [{ ...studioSrc, kind: "x" }] })).toThrow(/kind/);
    try { validateConfig({ ...config, botToken: "SECRET-not-a-token" }); } catch (e) { expect(String(e)).not.toContain("SECRET"); }
  });
  it("загрузка из файла (в т.ч. с BOM) и понятная ошибка", () => {
    const dir = mkdtempSync(join(tmpdir(), "zs-cfg-"));
    const p = join(dir, "config.json");
    writeFileSync(p, "﻿" + JSON.stringify(config));
    expect(loadConfig(p).ownerId).toBe(42);
    writeFileSync(p, "{ broken");
    expect(() => loadConfig(p)).toThrow(/JSON/);
    expect(() => loadConfig(join(dir, "none.json"))).toThrow(/Нет файла/);
  });
  it("проверки ввода мастера", () => {
    expect(isBotToken("123456:ABC-DEF_ghi")).toBe(true);
    expect(isBotToken("hello")).toBe(false);
    expect(isTelegramId("12345")).toBe(true);
    expect(isTelegramId("12a")).toBe(false);
  });
});
