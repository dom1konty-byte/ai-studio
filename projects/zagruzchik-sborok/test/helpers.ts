import { readFileSync } from "node:fs";
import { zipSync } from "fflate";
import type { Config, Source } from "../src/config.js";

export const fixture = (name: string) => JSON.parse(readFileSync(new URL(`./fixtures/${name}`, import.meta.url), "utf8"));

export const studioSrc: Source = { name: "studio", kind: "studio", owner: "me", repo: "studio", token: "github_pat_SECRETSECRET1234" };
export const repoSrc: Source = { name: "game", kind: "repo", owner: "me", repo: "game", token: "ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789", branch: "main" };
export const config: Config = {
  botToken: "123456:ABCDEF-fake-token-for-tests-0000",
  ownerId: 42,
  sources: [studioSrc, repoSrc],
};

export const zip = (files: Record<string, Uint8Array>) => zipSync(files, { level: 0 });
export const bytes = (n: number, fill = 7) => new Uint8Array(n).fill(fill);

export const jsonRes = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });
