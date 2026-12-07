import { existsSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { tmpdir } from "node:os";
import { describe, expect, it } from "vitest";
import { ArchiveTooBigError, NotFoundError, TooBigError } from "../src/errors.js";
import { byteLimit, extractBuild, safeName } from "../src/unzip.js";
import { bytes, zip } from "./helpers.js";

const URL_ = "https://github.com/me/studio/actions";

describe("распаковка", () => {
  it("достаёт .apk из папки внутри zip и удаляет временное", async () => {
    const z = zip({ "build/outputs/app-release.apk": bytes(100), "build/readme.txt": bytes(5) });
    const f = await extractBuild(z, ".apk", URL_);
    expect(f.name).toBe("app-release.apk");
    expect(f.size).toBe(100);
    expect(dirname(f.path).startsWith(join(tmpdir(), "zs-"))).toBe(true);
    expect(readFileSync(f.path).length).toBe(100);
    await f.dispose();
    expect(existsSync(f.path)).toBe(false);
  });

  it("берёт самый большой файл нужного расширения", async () => {
    const z = zip({ "a.apk": bytes(10), "b.apk": bytes(50), "c.ipa": bytes(70) });
    const f = await extractBuild(z, ".apk", URL_);
    expect(f.name).toBe("b.apk");
    await f.dispose();
  });

  it("путь ../evil.apk: архив отвергается, за пределы temp ничего не пишется", async () => {
    const z = zip({ "../../evil.apk": bytes(20) });
    await expect(extractBuild(z, ".apk", URL_)).rejects.toBeInstanceOf(NotFoundError);
    expect(existsSync(join(tmpdir(), "..", "evil.apk"))).toBe(false);
  });

  it("zip из файла на диске: потоково, только basename", async () => {
    const dir = mkdtempSync(join(tmpdir(), "zs-in-"));
    const p = join(dir, "a.zip");
    writeFileSync(p, zip({ "x/y/app.apk": bytes(300, 3) }));
    const f = await extractBuild(p, ".apk", URL_);
    expect(f.name).toBe("app.apk");
    expect(resolve(dirname(f.path)).startsWith(join(tmpdir(), "zs-"))).toBe(true);
    expect(readFileSync(f.path).length).toBe(300);
    await f.dispose();
  });

  it("byteLimit обрывает поток при превышении фактических байт", async () => {
    const { Readable } = await import("node:stream");
    const { pipeline } = await import("node:stream/promises");
    const { Writable } = await import("node:stream");
    const sink = new Writable({ write: (_c, _e, cb) => cb() });
    const err = await pipeline(Readable.from([Buffer.alloc(600), Buffer.alloc(600)]), byteLimit(1000, (n) => new TooBigError(n)), sink).catch((e) => e);
    expect(err).toBeInstanceOf(TooBigError);
  });

  it("safeName отбрасывает пути и странные символы", () => {
    expect(safeName("..\\..\\x\\a:b.apk", ".apk")).toBe("a_b.apk");
    expect(safeName("..apk", ".apk")).toBe("build.apk");
    for (const n of ["con.apk", "NUL.apk", "Aux.apk", "com1.apk", "LPT9.apk", "prn.apk"]) expect(safeName(n, ".apk")).toBe("build.apk");
    expect(safeName("app. .apk ", ".apk")).toBe("build.apk");
    expect(safeName("console.apk", ".apk")).toBe("console.apk");
  });

  it("zip без apk — «нет артефакта» со ссылкой на Actions", async () => {
    const z = zip({ "readme.txt": bytes(5), "game.ipa": bytes(5) });
    const err = await extractBuild(z, ".apk", URL_).catch((e) => e);
    expect(err).toBeInstanceOf(NotFoundError);
    expect(err.actionsUrl).toBe(URL_);
  });

  it("мусор вместо zip — тоже «нет артефакта»", async () => {
    await expect(extractBuild(bytes(30), ".apk", URL_)).rejects.toBeInstanceOf(NotFoundError);
  });

  it("файл больше лимита — TooBig без распаковки", async () => {
    const z = zip({ "big.apk": bytes(2000) });
    const err = await extractBuild(z, ".apk", URL_, { maxFileBytes: 1000 }).catch((e) => e);
    expect(err).toBeInstanceOf(TooBigError);
    expect(err.size).toBe(2000);
  });

  it("общий распакованный размер ограничен", async () => {
    const z = zip({ "a.apk": bytes(600), "junk.bin": bytes(600) });
    await expect(extractBuild(z, ".apk", URL_, { maxTotalBytes: 1000 })).rejects.toBeInstanceOf(ArchiveTooBigError);
  });
});
