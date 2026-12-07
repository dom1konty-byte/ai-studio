import type { Source } from "./config.js";
import { ArchiveTooBigError, AuthError, NetworkError, NotFoundError, RateLimitError, TooBigError } from "./errors.js";
import { createWriteStream } from "node:fs";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { Readable } from "node:stream";
import { pipeline } from "node:stream/promises";
import { byteLimit, extractBuild, TG_LIMIT, type Extracted, type UnzipOptions } from "./unzip.js";

export type Platform = "apk" | "ipa";

export interface Run {
  id: number;
  runNumber: number;
  headSha: string;
  htmlUrl: string;
  createdAt: string;
}

export interface Artifact {
  id: number;
  name: string;
  size: number;
  expired: boolean;
  url: string;
  createdAt: string;
}

export interface Build {
  source: Source;
  project: string;
  platform: Platform;
  branch: string;
  sha: string;
  runNumber: number;
  runUrl: string;
  createdAt: string;
  artifact: Artifact;
}

export interface FindResult {
  branch: string;
  builds: Partial<Record<Platform, Build>>;
}

/** Что бот просит у GitHub; в тестах подменяется. */
export interface BuildService {
  listProjects(src: Source): Promise<string[]>;
  find(src: Source, project: string, platforms: Platform[], branch?: string): Promise<FindResult>;
  download(build: Build): Promise<Extracted>;
}

/** Артефакт zip больше этого не качаем (1 ГБ файла + запас на упаковку). */
export const ZIP_LIMIT = 1.2 * 1024 * 1024 * 1024;
/** Без MTProto (нет apiId) zip больше этого качать нет смысла: внутри заведомо больше 50 МБ. */
export const SMALL_ZIP_LIMIT = 60 * 1024 * 1024;
const DOWNLOAD_TIMEOUT_MS = 30 * 60_000;
const MAX_RUNS = 10;
const API = "https://api.github.com";

export const actionsUrl = (s: Source) => `https://github.com/${s.owner}/${s.repo}/actions`;

// ---------- чистые функции разбора ----------

type Json = Record<string, any>;

/** Проекты студии: workflow-файл `<slug>.yml`, служебные `studio-*` пропускаем. */
export function parseWorkflows(json: Json): string[] {
  const out: string[] = [];
  for (const w of (json?.workflows ?? []) as Json[]) {
    if (w.state && w.state !== "active") continue;
    const m = /([^/\\]+)\.ya?ml$/i.exec(String(w.path ?? ""));
    if (!m || m[1].startsWith("studio-")) continue;
    if (!out.includes(m[1])) out.push(m[1]);
  }
  return out;
}

export function parseRuns(json: Json): Run[] {
  return ((json?.workflow_runs ?? []) as Json[]).map((r) => ({
    id: Number(r.id),
    runNumber: Number(r.run_number ?? 0),
    headSha: String(r.head_sha ?? ""),
    htmlUrl: String(r.html_url ?? ""),
    createdAt: String(r.created_at ?? ""),
  }));
}

export function parseArtifacts(json: Json): Artifact[] {
  return ((json?.artifacts ?? []) as Json[]).map((a) => ({
    id: Number(a.id),
    name: String(a.name ?? ""),
    size: Number(a.size_in_bytes ?? 0),
    expired: Boolean(a.expired),
    url: String(a.archive_download_url ?? ""),
    createdAt: String(a.created_at ?? ""),
  }));
}

const HINT: Record<Platform, RegExp> = { apk: /apk|android/i, ipa: /ipa|ios/i };

/**
 * studio: ровно `<slug>-apk` / `<slug>-ipa`.
 * repo: любой не истёкший; сначала с подходящим именем, потом нейтральные (без apk/ios в имени
 * у другой платформы). Нужное расширение внутри zip проверяется при распаковке.
 */
export function pickArtifact(
  kind: Source["kind"],
  slug: string,
  platform: Platform,
  artifacts: Artifact[],
): Artifact | null {
  const alive = artifacts.filter((a) => !a.expired);
  if (kind === "studio") return alive.find((a) => a.name === `${slug}-${platform}`) ?? null;
  const other: Platform = platform === "apk" ? "ipa" : "apk";
  return (
    alive.find((a) => HINT[platform].test(a.name)) ??
    alive.find((a) => !HINT[other].test(a.name)) ??
    null
  );
}

// ---------- клиент ----------

export interface ClientOptions {
  fetch?: typeof fetch;
  retryDelayMs?: number;
  /** Лимиты (в тестах уменьшаются). */
  zipLimit?: number;
  unzip?: UnzipOptions;
}

export class GitHubBuilds implements BuildService {
  private f: typeof fetch;
  private delay: number;
  private zipLimit: number;
  private unzipOpts: UnzipOptions;
  constructor(opts: ClientOptions = {}) {
    this.zipLimit = opts.zipLimit ?? ZIP_LIMIT;
    this.unzipOpts = opts.unzip ?? {};
    this.f = opts.fetch ?? fetch;
    this.delay = opts.retryDelayMs ?? 500;
  }

  /** Запрос с одним повтором при сбое сети / 5xx. token=null — без Authorization. */
  private async send(url: string, token: string | null, timeoutMs = 30_000, manual = false): Promise<Response> {
    const headers: Record<string, string> = {
      Accept: "application/vnd.github+json",
      "X-GitHub-Api-Version": "2022-11-28",
      "User-Agent": "zagruzchik-sborok-bot",
    };
    if (token) headers.Authorization = `Bearer ${token}`;
    let last: Response | undefined;
    for (let attempt = 0; attempt < 2; attempt++) {
      try {
        const res = await this.f(url, {
          headers,
          signal: AbortSignal.timeout(timeoutMs),
          ...(manual ? { redirect: "manual" as const } : {}),
        });
        if (res.status < 500) return res;
        await res.body?.cancel().catch(() => {});
        last = res;
      } catch {
        last = undefined;
      }
      if (attempt === 0 && this.delay) await new Promise((r) => setTimeout(r, this.delay));
    }
    throw new NetworkError(last ? `GitHub ответил ${last.status}` : "Нет связи с GitHub");
  }

  private async json(url: string, src: Source): Promise<Json> {
    const res = await this.send(url, src.token);
    this.checkRateLimit(res);
    if (res.status === 401 || res.status === 403 || res.status === 404) throw new AuthError(res.status, src.name);
    if (!res.ok) throw new NetworkError(`GitHub ответил ${res.status}`);
    try {
      return (await res.json()) as Json;
    } catch {
      throw new NetworkError("GitHub прислал непонятный ответ");
    }
  }

  private checkRateLimit(res: Response) {
    if (res.status === 429 || (res.status === 403 && res.headers.get("x-ratelimit-remaining") === "0")) {
      res.body?.cancel().catch(() => {});
      throw new RateLimitError();
    }
  }

  private repoUrl(s: Source) {
    return `${API}/repos/${encodeURIComponent(s.owner)}/${encodeURIComponent(s.repo)}`;
  }

  /** Проверка доступа токена к репозиторию (мастер первого запуска). */
  async checkAccess(src: Source): Promise<{ defaultBranch: string }> {
    const j = await this.json(this.repoUrl(src), src);
    return { defaultBranch: String(j.default_branch ?? "main") };
  }

  async listProjects(src: Source): Promise<string[]> {
    if (src.kind === "repo") return [src.name];
    const j = await this.json(`${this.repoUrl(src)}/actions/workflows?per_page=100`, src);
    return parseWorkflows(j);
  }

  async find(src: Source, project: string, platforms: Platform[], branch?: string): Promise<FindResult> {
    let br = branch ?? (src.kind === "studio" ? undefined : src.branch);
    // studio: ветка всегда <slug> (поле branch игнорируется); `main` — через /get … main.
    if (!br) br = src.kind === "studio" ? project : (await this.checkAccess(src)).defaultBranch;
    const q = `branch=${encodeURIComponent(br)}&status=success&per_page=${MAX_RUNS}`;
    const runsUrl =
      src.kind === "studio"
        ? `${this.repoUrl(src)}/actions/workflows/${encodeURIComponent(project)}.yml/runs?${q}`
        : `${this.repoUrl(src)}/actions/runs?${q}`;
    const runs = parseRuns(await this.json(runsUrl, src)).slice(0, MAX_RUNS);

    const builds: FindResult["builds"] = {};
    const need = new Set(platforms);
    for (const run of runs) {
      if (!need.size) break;
      const arts = parseArtifacts(await this.json(`${this.repoUrl(src)}/actions/runs/${run.id}/artifacts?per_page=100`, src));
      for (const p of [...need]) {
        const a = pickArtifact(src.kind, project, p, arts);
        if (!a) continue;
        builds[p] = {
          source: src, project, platform: p, branch: br, sha: run.headSha, runNumber: run.runNumber,
          runUrl: run.htmlUrl, createdAt: run.createdAt, artifact: a,
        };
        need.delete(p);
      }
    }
    return { branch: br, builds };
  }

  async download(b: Build): Promise<Extracted> {
    try {
      return await this.downloadOne(b);
    } catch (e) {
      if (!(e instanceof NotFoundError) || b.source.kind !== "repo") throw e;
      // repo: в артефакте нет нужного файла — пробуем следующие успешные run (всего не больше MAX_RUNS).
      const src = b.source;
      const q = `branch=${encodeURIComponent(b.branch)}&status=success&per_page=${MAX_RUNS}`;
      const runs = parseRuns(await this.json(`${this.repoUrl(src)}/actions/runs?${q}`, src)).slice(0, MAX_RUNS);
      const idx = runs.findIndex((r) => r.runNumber === b.runNumber);
      let err: unknown = e;
      for (const run of runs.slice(idx + 1)) {
        const arts = parseArtifacts(await this.json(`${this.repoUrl(src)}/actions/runs/${run.id}/artifacts?per_page=100`, src));
        const a = pickArtifact("repo", b.project, b.platform, arts);
        if (!a) continue;
        try {
          return await this.downloadOne({
            ...b, sha: run.headSha, runNumber: run.runNumber, runUrl: run.htmlUrl, createdAt: run.createdAt, artifact: a,
          });
        } catch (e2) {
          if (!(e2 instanceof NotFoundError)) throw e2;
          err = e2;
        }
      }
      throw err;
    }
  }

  private async downloadOne(b: Build): Promise<Extracted> {
    const src = b.source;
    const actions = actionsUrl(src);
    if (b.artifact.size > this.zipLimit) throw new TooBigError(b.artifact.size, b.runUrl);
    let res = await this.send(b.artifact.url, src.token, DOWNLOAD_TIMEOUT_MS, true);
    if (res.status >= 300 && res.status < 400) {
      const loc = res.headers.get("location");
      await res.body?.cancel().catch(() => {});
      if (!loc) throw new NetworkError("GitHub не дал ссылку на файл");
      if (!isAllowedRedirect(loc)) throw new NetworkError("GitHub дал подозрительную ссылку на файл");
      res = await this.send(loc, null, DOWNLOAD_TIMEOUT_MS); // хранилище: БЕЗ Authorization
    }
    this.checkRateLimit(res);
    if (res.status === 410) throw new NotFoundError(actions);
    if (res.status === 401 || res.status === 403 || res.status === 404) throw new AuthError(res.status, src.name);
    if (!res.ok) throw new NetworkError(`GitHub ответил ${res.status}`);
    const declared = Number(res.headers.get("content-length") ?? 0);
    if (declared > this.zipLimit) {
      await res.body?.cancel().catch(() => {});
      throw new TooBigError(declared, b.runUrl);
    }
    const dir = await mkdtemp(join(tmpdir(), "zs-"));
    try {
      const zipPath = join(dir, "artifact.zip");
      await saveLimited(res, zipPath, b.runUrl, this.zipLimit);
      return await extractBuild(zipPath, b.platform === "apk" ? ".apk" : ".ipa", actions, this.unzipOpts);
    } catch (e) {
      if (e instanceof ArchiveTooBigError) throw new ArchiveTooBigError(e.size, b.runUrl);
      if (e instanceof TooBigError) throw new TooBigError(e.size, b.runUrl);
      throw e;
    } finally {
      await rm(dir, { recursive: true, force: true }).catch(() => {});
    }
  }
}

const REDIRECT_HOSTS = [".githubusercontent.com", ".blob.core.windows.net", ".github.com"];

/** Редирект на скачивание: только https и хосты GitHub / его хранилища. */
export function isAllowedRedirect(loc: string): boolean {
  let u: URL;
  try {
    u = new URL(loc);
  } catch {
    return false;
  }
  if (u.protocol !== "https:") return false;
  const h = u.hostname.toLowerCase();
  return h === "github.com" || REDIRECT_HOSTS.some((s) => h.endsWith(s));
}

/** Стримит тело в файл, прерываясь при превышении лимита фактических байт. */
export async function saveLimited(res: Response, path: string, runUrl: string, limit = ZIP_LIMIT): Promise<void> {
  if (!res.body) throw new NetworkError("Загрузка прервалась");
  try {
    await pipeline(
      Readable.fromWeb(res.body as never),
      byteLimit(limit, (n) => new TooBigError(n, runUrl)),
      createWriteStream(path, { mode: 0o600 }),
    );
  } catch (e) {
    if (e instanceof TooBigError) throw e;
    throw new NetworkError("Загрузка прервалась");
  }
}

export { TG_LIMIT };
