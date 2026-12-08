import { execFile } from "node:child_process";
import { readFileSync, renameSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { errText } from "./redact.js";

export interface Source {
  name: string;
  kind: "studio" | "repo";
  owner: string;
  repo: string;
  token: string;
  branch?: string;
}

export interface Config {
  botToken: string;
  ownerId: number;
  sources: Source[];
  /** Большие файлы (MTProto): с https://my.telegram.org. apiHash и mtprotoSession — секреты. */
  apiId?: number;
  apiHash?: string;
  mtprotoSession?: string;
}

export class ConfigError extends Error {}

export const isBotToken = (s: string) => /^\d+:[A-Za-z0-9_-]{6,}$/.test(s.trim());
export const isTelegramId = (s: string) => /^\d{1,15}$/.test(s.trim());

export function configPath(): string {
  return resolve(process.env.ZS_CONFIG || "config.json");
}

const str = (v: unknown) => (typeof v === "string" ? v.trim() : "");

/** Проверка структуры. В тексте ошибок значений токенов нет. */
export function validateConfig(raw: unknown): Config {
  if (!raw || typeof raw !== "object") throw new ConfigError("config.json: ожидается объект");
  const o = raw as Record<string, unknown>;
  const botToken = str(o.botToken);
  if (!isBotToken(botToken)) throw new ConfigError("config.json: botToken не похож на токен бота (123456:ABC-DEF)");
  const ownerId = Number(o.ownerId);
  if (!Number.isInteger(ownerId) || ownerId <= 0) throw new ConfigError("config.json: ownerId должен быть числом");
  if (!Array.isArray(o.sources)) throw new ConfigError("config.json: sources должен быть списком");
  const sources = o.sources.map((s, i): Source => {
    const x = (s ?? {}) as Record<string, unknown>;
    const where = `config.json: источник №${i + 1}`;
    const name = str(x.name);
    if (!name) throw new ConfigError(`${where}: нет name`);
    if (x.kind !== "studio" && x.kind !== "repo") throw new ConfigError(`${where}: kind — studio или repo`);
    const owner = str(x.owner);
    const repo = str(x.repo);
    const token = str(x.token);
    if (!owner || !repo) throw new ConfigError(`${where}: нужны owner и repo`);
    if (!token) throw new ConfigError(`${where}: нет token`);
    const branch = str(x.branch);
    return { name, kind: x.kind, owner, repo, token, ...(branch ? { branch } : {}) };
  });
  const apiIdRaw = o.apiId === undefined || o.apiId === null || o.apiId === "" ? 0 : Number(o.apiId);
  if (apiIdRaw !== 0 && (!Number.isInteger(apiIdRaw) || apiIdRaw <= 0)) throw new ConfigError("config.json: apiId должен быть числом");
  const apiHash = str(o.apiHash);
  const mtprotoSession = str(o.mtprotoSession);
  return {
    botToken, ownerId, sources,
    ...(apiIdRaw ? { apiId: apiIdRaw } : {}),
    ...(apiHash ? { apiHash } : {}),
    ...(mtprotoSession ? { mtprotoSession } : {}),
  };
}

export const isApiId = (s: string) => /^\d{3,12}$/.test(s.trim());
export const isApiHash = (s: string) => /^[0-9a-fA-F]{32}$/.test(s.trim());

/** Дописать поля в существующий config.json, не трогая остальное. */
export function patchConfig(patch: Record<string, unknown>, path = configPath()): void {
  let raw: Record<string, unknown>;
  try {
    raw = JSON.parse(readFileSync(path, "utf8").replace(/^﻿/, ""));
  } catch {
    throw new ConfigError(`Нет файла ${path} или он повреждён`);
  }
  writeAtomic(path, JSON.stringify({ ...raw, ...patch }, null, 2) + "\n");
}

export function loadConfig(path = configPath()): Config {
  let text: string;
  try {
    text = readFileSync(path, "utf8");
  } catch {
    throw new ConfigError(`Нет файла ${path}`);
  }
  try {
    return validateConfig(JSON.parse(text.replace(/^﻿/, "")));
  } catch (e) {
    if (e instanceof ConfigError) throw e;
    throw new ConfigError("config.json: не удалось прочитать JSON (проверь запятые и кавычки)");
  }
}

export function saveConfig(cfg: Config, path = configPath()): void {
  writeAtomic(path, JSON.stringify(cfg, null, 2) + "\n");
}

/** Запись через временный файл + rename: обрыв посреди записи не портит config.json. */
function writeAtomic(path: string, text: string): void {
  const tmp = `${path}.${process.pid}.tmp`;
  writeFileSync(tmp, text, { mode: 0o600 });
  renameSync(tmp, path);
  restrictWindowsAcl(path);
}

/** Windows: mode 0o600 не работает — оставляем доступ к файлу только текущему пользователю. */
export function restrictWindowsAcl(path: string): void {
  if (process.platform !== "win32") return;
  const user = process.env.USERNAME;
  if (!user) return;
  execFile("icacls", [path, "/inheritance:r", "/grant:r", `${user}:F`], (err) => {
    if (err) console.error(new Date().toISOString(), "icacls:", errText(err));
  });
}
