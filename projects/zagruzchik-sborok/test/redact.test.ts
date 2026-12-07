import { describe, expect, it } from "vitest";
import { isBotToken, isTelegramId, loadConfig, validateConfig } from "../src/config.js";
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
