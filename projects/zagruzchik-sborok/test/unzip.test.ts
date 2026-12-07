import { existsSync, readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { tmpdir } from "node:os";
import { describe, expect, it } from "vitest";
import { ArchiveTooBigError, NotFoundError, TooBigError } from "../src/errors.js";
import { extractBuild, safeName } from "../src/unzip.js";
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

  it("путь ../evil.apk не выходит за временную папку", async () => {
    const z = zip({ "../../evil.apk": bytes(20) });
    const f = await extractBuild(z, ".apk", URL_);
    const root = resolve(dirname(f.path));
    expect(f.name).toBe("evil.apk");
    expect(root.startsWith(join(tmpdir(), "zs-"))).toBe(true);
    expect(existsSync(resolve(root, "..", "evil.apk"))).toBe(false);
    await f.dispose();
  });

  it("safeName отбрасывает пути и странные символы", () => {
    expect(safeName("..\\..\\x\\a:b.apk", ".apk")).toBe("a_b.apk");
    expect(safeName("..apk", ".apk")).toBe("build.apk");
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
