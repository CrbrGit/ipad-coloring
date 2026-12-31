// Exchanges backups with the web app's own code, in Node 22 or later. WEB is a checkout of ipad-coloring-web.
//   node scripts/web_backup.mjs write WEB FILE   makes the backup that the tests read
//   node scripts/web_backup.mjs read WEB FILE    reads a backup of this app as the web app does
import { readFile, writeFile } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";

const [, , action, web, file] = process.argv, base = pathToFileURL(`${resolve(web)}/`);
const values = new Map([["coloring-settings", JSON.stringify({ sounds: false, showTimer: true, table: "sage", mode: "free" })]]);
Object.defineProperty(globalThis, "localStorage", { value: { getItem: (k) => values.get(k) ?? null, setItem: (k, v) => values.set(k, v) } });
const load = (name) => import(new URL(`site/js/${name}.js`, base));
const { createBackup, readBackup } = await load("backup"), { store } = await load("store"), { unpack } = await load("drawing"), { Game } = await load("game");

if (action === "write") {
  const bytes = async (path) => { const b = await readFile(new URL(`tests/library/${path}`, base)); return b.buffer.slice(b.byteOffset, b.byteOffset + b.length); };
  const fox = await bytes("drawings/p-357ffa9d8f9e551c-2.bin"), tower = await bytes("drawings/p-056cdbed9acff78d-1.bin"), thumb = await bytes("thumbs/p-357ffa9d8f9e551c.jpg");
  const record = async (picture, drawing, mode, play, more) => {
    const game = Game.create({ picture, drawing: await unpack(drawing), mode });
    play(game);
    return { picture, mode, level: game.drawing.level, areas: game.total, steps: game.steps, hints: game.hints, seconds: game.seconds, drawing, thumb, ...more(game) };
  };
  const fill = (game, n) => { for (let i = 0; i < n; i++) game.fill(i, game.drawing.areas[i][0]); };
  const content = {
    games: [
      await record("p-357ffa9d8f9e551c", fox, "numbers", (g) => { g.hint(g.nextColour()); g.hint(g.nextColour()); fill(g, 5); g.seconds = 61; }, (g) => ({ progress: g.progress, updatedAt: 1798700000123 })),
      await record("p-056cdbed9acff78d", tower, "free", (g) => { g.paint(0, "#12ab56"); g.paint(1, "#ff0000"); g.paint(1, null); }, (g) => ({ progress: g.progress, updatedAt: 1798700000456, thumb: null })),
    ],
    finished: [await record("p-056cdbed9acff78d", tower, "numbers", (g) => { fill(g, g.total); g.seconds = 1234; }, () => ({ id: "11111111-2222-4333-8444-555555555555", finishedAt: 1798600000000 }))],
    photos: [{ id: "my-99999999-2222-4333-8444-555555555555", addedAt: 1798500000000, thumb, drawings: { 2: fox } }],
  };
  store.everything = async () => content;
  await writeFile(file, await (await createBackup()).text());
} else {
  const { games, finished, photos, settings } = await readBackup(new File([await readFile(file)], "backup.json"));
  console.log(JSON.stringify({ settings, games: games.map((g) => [g.picture, g.mode, g.steps.length, g.hints, g.seconds, g.progress, g.updatedAt, g.thumb?.byteLength]),
    finished: finished.map((f) => [f.id, f.picture, f.steps.length, f.level, f.finishedAt]), photos: photos.map((p) => [p.id, p.addedAt, p.thumb.byteLength, Object.keys(p.drawings)]) }, null, 1));
}
