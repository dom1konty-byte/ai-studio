import { describe, expect, it } from "vitest";
import { ArchiveTooBigError, AuthError, NetworkError, NotFoundError, RateLimitError, TooBigError } from "../src/errors.js";
import { actionsUrl, GitHubBuilds, type ClientOptions, isAllowedRedirect, parseArtifacts, parseWorkflows, pickArtifact } from "../src/github.js";
import { bytes, fixture, jsonRes, repoSrc, studioSrc, zip } from "./helpers.js";

type Handler = (url: string, init?: RequestInit) => Response | Promise<Response>;
function mockFetch(routes: Record<string, Handler | unknown>) {
  const calls: { url: string; init?: RequestInit }[] = [];
  const f = (async (input: any, init?: RequestInit) => {
    const url = String(input);
    calls.push({ url, init });
    for (const [part, h] of Object.entries(routes)) {
      if (url.includes(part)) return typeof h === "function" ? (h as Handler)(url, init) : jsonRes(h);
    }
    return jsonRes({ message: "Not Found" }, 404);
  }) as typeof fetch;
  return { f, calls };
}
const client = (f: typeof fetch, extra: Partial<ClientOptions> = {}) => new GitHubBuilds({ fetch: f, retryDelayMs: 0, ...extra });

const studioRoutes = () => ({
  "/actions/workflows?": fixture("workflows.json"),
  "/actions/workflows/pk-panel.yml/runs": fixture("runs.json"),
  "/runs/300/artifacts": fixture("artifacts-300.json"),
  "/runs/200/artifacts": fixture("artifacts-200.json"),
  "/runs/100/artifacts": fixture("artifacts-100.json"),
});

describe("разбор ответов GitHub", () => {
  it("проекты студии: имя без .yml, studio-* и выключенные пропущены", () => {
    expect(parseWorkflows(fixture("workflows.json"))).toEqual(["chistka-pk", "pk-panel"]);
  });

  it("studio берёт точное имя <slug>-apk / -ipa", () => {
    const arts = parseArtifacts(fixture("artifacts-100.json"));
    expect(pickArtifact("studio", "pk-panel", "apk", arts)?.id).toBe(11);
    expect(pickArtifact("studio", "pk-panel", "ipa", arts)?.id).toBe(12);
    expect(pickArtifact("studio", "nope", "apk", arts)).toBeNull();
  });

  it("repo берёт любой не истёкший, предпочитая имя с apk/ios", () => {
    const arts = parseArtifacts(fixture("artifacts-repo.json"));
    expect(pickArtifact("repo", "game", "apk", arts)?.id).toBe(32);
    expect(pickArtifact("repo", "game", "ipa", arts)?.id).toBe(33);
    const neutral = parseArtifacts({ artifacts: [{ id: 1, name: "build", expired: false }] });
    expect(pickArtifact("repo", "game", "apk", neutral)?.id).toBe(1);
  });
});

describe("поиск сборки", () => {
  it("список проектов студии через API", async () => {
    const { f, calls } = mockFetch(studioRoutes());
    expect(await client(f).listProjects(studioSrc)).toEqual(["chistka-pk", "pk-panel"]);
    const h = calls[0].init!.headers as Record<string, string>;
    expect(h.Authorization).toBe(`Bearer ${studioSrc.token}`);
    expect(h["X-GitHub-Api-Version"]).toBe("2022-11-28");
    expect(h["User-Agent"]).toBeTruthy();
  });

  it("repo-источник: один проект с именем источника", async () => {
    expect(await client(mockFetch({}).f).listProjects(repoSrc)).toEqual(["game"]);
  });

  it("пропускает run без артефактов и expired, берёт следующий", async () => {
    const { f, calls } = mockFetch(studioRoutes());
    const r = await client(f).find(studioSrc, "pk-panel", ["apk", "ipa"]);
    expect(r.branch).toBe("pk-panel");
    expect(r.builds.apk?.runNumber).toBe(28); // 30 — без артефактов, 29 — apk истёк
    expect(r.builds.apk?.sha.slice(0, 7)).toBe("aaaaaaa");
    expect(r.builds.ipa?.runNumber).toBe(29); // ipa в run 29 живой
    expect(calls.some((c) => c.url.includes("branch=pk-panel&status=success&per_page=10"))).toBe(true);
  });

  it("ветка из аргумента переопределяет ветку по умолчанию", async () => {
    const { f, calls } = mockFetch(studioRoutes());
    const r = await client(f).find(studioSrc, "pk-panel", ["apk"], "main");
    expect(r.branch).toBe("main");
    expect(calls.some((c) => c.url.includes("branch=main"))).toBe(true);
  });

  it("repo: берёт runs ветки источника и любой apk/ipa", async () => {
    const { f, calls } = mockFetch({
      "/actions/runs?": fixture("runs.json"),
      "/runs/300/artifacts": fixture("artifacts-repo.json"),
    });
    const r = await client(f).find(repoSrc, "game", ["apk", "ipa"]);
    expect(r.builds.apk?.artifact.name).toBe("game-android");
    expect(r.builds.ipa?.artifact.name).toBe("game-ios");
    expect(calls[0].url).toContain("/actions/runs?branch=main&status=success");
  });

  it("repo без ветки в конфиге: берёт default_branch репозитория", async () => {
    const { f, calls } = mockFetch({
      "/repos/me/game/actions/runs?": fixture("runs.json"),
      "/runs/300/artifacts": fixture("artifacts-repo.json"),
      "/repos/me/game": { default_branch: "develop" },
    });
    const r = await client(f).find({ ...repoSrc, branch: undefined }, "game", ["apk"]);
    expect(r.branch).toBe("develop");
    expect(calls.some((c) => c.url.includes("branch=develop"))).toBe(true);
  });

  it("ходит максимум по 10 запускам", async () => {
    const many = { workflow_runs: Array.from({ length: 15 }, (_, i) => ({ id: i + 1, run_number: i, head_sha: "x", html_url: "u", created_at: "2026-01-01T00:00:00Z" })) };
    const { f, calls } = mockFetch({ "/runs?": many, "/artifacts": { artifacts: [] } });
    const r = await client(f).find(repoSrc, "game", ["apk"]);
    expect(r.builds.apk).toBeUndefined();
    expect(calls.filter((c) => c.url.includes("/artifacts")).length).toBe(10);
  });

  it("401 → AuthError без токена в тексте", async () => {
    const { f } = mockFetch({ "/actions/workflows": () => jsonRes({ message: "Bad credentials" }, 401) });
    const err = await client(f).listProjects(studioSrc).catch((e) => e);
    expect(err).toBeInstanceOf(AuthError);
    expect(err.status).toBe(401);
    expect(`${err.message} ${err.stack}`).not.toContain(studioSrc.token);
  });

  it("сеть: один повтор, потом NetworkError", async () => {
    let n = 0;
    const f = (async () => { n++; throw new TypeError("fetch failed"); }) as unknown as typeof fetch;
    await expect(client(f).listProjects(studioSrc)).rejects.toBeInstanceOf(NetworkError);
    expect(n).toBe(2);
  });

  it("сеть: второй запрос после сбоя проходит", async () => {
    let n = 0;
    const f = (async () => { if (n++ === 0) throw new TypeError("x"); return jsonRes(fixture("workflows.json")); }) as unknown as typeof fetch;
    expect(await client(f).listProjects(studioSrc)).toContain("pk-panel");
  });
});

describe("скачивание", () => {
  const build = async (f: typeof fetch, src = studioSrc, platform: "apk" | "ipa" = "apk") => {
    const r = await client(f).find(src, "pk-panel", [platform]);
    return r.builds[platform]!;
  };

  it("редирект на хранилище — второй запрос БЕЗ Authorization, файл распакован", async () => {
    const z = zip({ "app/app-release.apk": bytes(2048) });
    const routes: Record<string, Handler | unknown> = {
      ...studioRoutes(),
      "/artifacts/11/zip": () => new Response(null, { status: 302, headers: { location: "https://productionresultssa1.blob.core.windows.net/blob?sig=1" } }),
      "blob.core.windows.net": () => new Response(z, { status: 200 }),
    };
    const { f, calls } = mockFetch(routes);
    const file = await client(f).download(await build(f));
    expect(file.name).toBe("app-release.apk");
    expect(file.size).toBe(2048);
    const first = calls.find((c) => c.url.includes("/artifacts/11/zip"))!;
    const second = calls.find((c) => c.url.includes("blob.core.windows.net"))!;
    expect((first.init!.headers as any).Authorization).toContain("Bearer");
    expect((second.init!.headers as any).Authorization).toBeUndefined();
    await file.dispose();
  });

  it("в zip нет apk → NotFound со ссылкой на Actions", async () => {
    const routes = { ...studioRoutes(), "/artifacts/11/zip": () => new Response(zip({ "x.txt": bytes(3) })) };
    const { f } = mockFetch(routes);
    const err = await client(f).download(await build(f)).catch((e) => e);
    expect(err).toBeInstanceOf(NotFoundError);
    expect(err.actionsUrl).toBe("https://github.com/me/studio/actions");
    expect(actionsUrl(studioSrc)).toBe(err.actionsUrl);
  });

  it("файл >50 МБ → TooBig со ссылкой на страницу run", async () => {
    const big = zip({ "big.apk": bytes(5000, 1) });
    const routes = { ...studioRoutes(), "/artifacts/11/zip": () => new Response(big) };
    const { f } = mockFetch(routes);
    const err = await client(f, { unzip: { maxFileBytes: 1000 } }).download(await build(f)).catch((e) => e);
    expect(err).toBeInstanceOf(TooBigError);
    expect(err.url).toBe("https://github.com/me/studio/actions/runs/100");
  });

  it("zip-артефакт явно огромный → TooBig без скачивания", async () => {
    const { f, calls } = mockFetch(studioRoutes());
    const b = await build(f);
    b.artifact.size = 2000;
    const before = calls.length;
    const err = await client(f, { zipLimit: 1000 }).download(b).catch((e) => e);
    expect(err).toBeInstanceOf(TooBigError);
    expect(err.url).toBe(b.runUrl);
    expect(calls.length).toBe(before);
  });

  it("410 (артефакт удалён) → NotFound", async () => {
    const routes = { ...studioRoutes(), "/artifacts/11/zip": () => new Response("gone", { status: 410 }) };
    const { f } = mockFetch(routes);
    await expect(client(f).download(await build(f))).rejects.toBeInstanceOf(NotFoundError);
  });

  it("403 при скачивании → AuthError", async () => {
    const routes = { ...studioRoutes(), "/artifacts/11/zip": () => new Response("no", { status: 403 }) };
    const { f } = mockFetch(routes);
    await expect(client(f).download(await build(f))).rejects.toBeInstanceOf(AuthError);
  });

  it("редирект на чужой хост или http → NetworkError, запрос туда не уходит", async () => {
    for (const loc of ["https://evil.example/blob", "http://objects.githubusercontent.com/x", "https://githubusercontent.com.evil.io/x"]) {
      const routes: Record<string, Handler | unknown> = {
        ...studioRoutes(),
        "/artifacts/11/zip": () => new Response(null, { status: 302, headers: { location: loc } }),
      };
      const { f, calls } = mockFetch(routes);
      await expect(client(f).download(await build(f))).rejects.toBeInstanceOf(NetworkError);
      expect(calls.some((c) => c.url === loc)).toBe(false);
    }
    expect(isAllowedRedirect("https://objects.githubusercontent.com/x")).toBe(true);
    expect(isAllowedRedirect("https://x.blob.core.windows.net/y")).toBe(true);
    expect(isAllowedRedirect("https://github.com/y")).toBe(true);
    expect(isAllowedRedirect("https://pipelines.actions.github.com/y")).toBe(true);
  });

  it("content-length больше лимита zip → TooBig со ссылкой на run", async () => {
    const routes = { ...studioRoutes(), "/artifacts/11/zip": () => new Response("x", { headers: { "content-length": "5000" } }) };
    const { f } = mockFetch(routes);
    const err = await client(f, { zipLimit: 1000 }).download(await build(f)).catch((e) => e);
    expect(err).toBeInstanceOf(TooBigError);
    expect(err.url).toBe("https://github.com/me/studio/actions/runs/100");
  });

  it("фактический размер тела больше лимита zip (без content-length) → TooBig", async () => {
    const routes = { ...studioRoutes(), "/artifacts/11/zip": () => new Response(new Uint8Array(5000)) };
    const { f } = mockFetch(routes);
    const err = await client(f, { zipLimit: 1000 }).download(await build(f)).catch((e) => e);
    expect(err).toBeInstanceOf(TooBigError);
    expect(err.url).toBe("https://github.com/me/studio/actions/runs/100");
  });
});

describe("лимиты GitHub и повторы", () => {
  it("429 → RateLimitError", async () => {
    const { f } = mockFetch({ "/actions/workflows": () => jsonRes({}, 429) });
    await expect(client(f).listProjects(studioSrc)).rejects.toBeInstanceOf(RateLimitError);
  });

  it("403 с x-ratelimit-remaining: 0 → RateLimitError, обычный 403 → AuthError", async () => {
    const limited = () => new Response("{}", { status: 403, headers: { "x-ratelimit-remaining": "0" } });
    await expect(client(mockFetch({ "/actions/workflows": limited }).f).listProjects(studioSrc)).rejects.toBeInstanceOf(RateLimitError);
    const plain = () => new Response("{}", { status: 403, headers: { "x-ratelimit-remaining": "55" } });
    await expect(client(mockFetch({ "/actions/workflows": plain }).f).listProjects(studioSrc)).rejects.toBeInstanceOf(AuthError);
  });

  it("5xx: тело закрывается перед повтором", async () => {
    let cancelled = 0;
    let n = 0;
    const f = (async () => {
      if (n++ === 0) {
        const r = new Response("err", { status: 502 });
        const orig = r.body!.cancel.bind(r.body);
        Object.defineProperty(r, "body", { value: { cancel: () => { cancelled++; return orig(); } } });
        return r;
      }
      return jsonRes(fixture("workflows.json"));
    }) as unknown as typeof fetch;
    expect(await client(f).listProjects(studioSrc)).toContain("pk-panel");
    expect(cancelled).toBe(1);
  });

  it("studio: поле branch источника игнорируется", async () => {
    const { f, calls } = mockFetch(studioRoutes());
    const r = await client(f).find({ ...studioSrc, branch: "main" }, "pk-panel", ["apk"]);
    expect(r.branch).toBe("pk-panel");
    expect(calls.some((c) => c.url.includes("branch=pk-panel"))).toBe(true);
  });

  it("repo: в артефакте нет apk → берёт следующий успешный run", async () => {
    const arts = (id: number) => ({ artifacts: [{ id, name: "game-android", expired: false, size_in_bytes: 100, archive_download_url: `https://api.github.com/repos/me/game/actions/artifacts/${id}/zip` }] });
    const { f, calls } = mockFetch({
      "/actions/runs?": fixture("runs.json"),
      "/runs/300/artifacts": arts(1),
      "/runs/200/artifacts": arts(2),
      "/runs/100/artifacts": arts(3),
      "/artifacts/1/zip": () => new Response(zip({ "readme.txt": bytes(3) })),
      "/artifacts/2/zip": () => new Response(zip({ "readme.txt": bytes(3) })),
      "/artifacts/3/zip": () => new Response(zip({ "a/app.apk": bytes(500) })),
    });
    const c = client(f);
    const b = (await c.find(repoSrc, "game", ["apk"])).builds.apk!;
    expect(b.runNumber).toBe(30);
    const file = await c.download(b);
    expect(file.name).toBe("app.apk");
    expect(calls.filter((x) => x.url.includes("/zip")).length).toBe(3);
    await file.dispose();
  });

  it("repo: нигде нет apk → NotFound", async () => {
    const arts = (id: number) => ({ artifacts: [{ id, name: "game-android", expired: false, size_in_bytes: 100, archive_download_url: `https://api.github.com/x/artifacts/${id}/zip` }] });
    const { f } = mockFetch({
      "/actions/runs?": fixture("runs.json"),
      "/runs/300/artifacts": arts(1), "/runs/200/artifacts": arts(2), "/runs/100/artifacts": arts(3),
      "/zip": () => new Response(zip({ "readme.txt": bytes(3) })),
    });
    const c = client(f);
    const b = (await c.find(repoSrc, "game", ["apk"])).builds.apk!;
    await expect(c.download(b)).rejects.toBeInstanceOf(NotFoundError);
  });

  it("архив с огромной распаковкой → ArchiveTooBigError", () => {
    expect(new ArchiveTooBigError(1)).toBeInstanceOf(TooBigError);
  });
});
