// Records docs/demo.gif: the dashboard while backend-app2 is stopped and started again.
// Start the stack and traffic first (make up, then make traffic DURATION=600), wait
// three minutes so the graphs fill, then run:
//   npm install --no-save playwright && npx playwright install chromium
//   node docs/record-demo.mjs /tmp/hmls-video
// and convert the .webm it writes with the ffmpeg command at the end of this file.
import { chromium } from "playwright";
import { execSync } from "node:child_process";
const out = process.argv[2];
const W = 1400, H = 900;
const b = await chromium.launch();
const ctx = await b.newContext({ viewport: { width: W, height: H }, colorScheme: "dark", recordVideo: { dir: out, size: { width: W, height: H } } });
const p = await ctx.newPage();
await p.goto("http://localhost:3000/d/hmls-haproxy?from=now-3m&to=now&refresh=5s&kiosk");
await p.waitForLoadState("networkidle");
await p.waitForTimeout(3000);
// A caption bar that names the command being run.
const caption = (text) => p.evaluate((t) => {
  let el = document.getElementById("rec-caption");
  if (!el) {
    el = document.createElement("div");
    el.id = "rec-caption";
    el.style.cssText = "position:fixed;left:50%;top:14px;transform:translateX(-50%);z-index:99999;font:600 18px ui-monospace,Menlo,monospace;color:#fff;background:rgba(0,0,0,.85);border:1px solid #444;border-radius:8px;padding:10px 18px";
    document.body.appendChild(el);
  }
  el.textContent = t;
  el.style.display = t ? "block" : "none";
}, text);
await caption("$ make traffic   # mixed requests through HAProxy");
await p.waitForTimeout(7000);
await caption("$ docker compose stop backend-app2");
execSync("docker stop hmls-backend-app2-1", { stdio: "ignore" });
await p.waitForTimeout(24000);
await caption("$ docker compose start backend-app2");
execSync("docker start hmls-backend-app2-1", { stdio: "ignore" });
await p.waitForTimeout(22000);
await ctx.close();
await b.close();

// ffmpeg -ss 2.5 -i /tmp/hmls-video/<file>.webm -vf "setpts=PTS/3,fps=10,scale=1000:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5:diff_mode=rectangle" -loop 0 docs/demo.gif
