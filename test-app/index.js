const express = require("express");

const appId = process.env.APPID ?? "unknown";
const port = Number(process.env.PORT ?? 9999);

const app = express();

app.get("/healthz", (req, res) => res.send("ok"));

app.get("/", (req, res) => res.send(`appid: ${appId} home page: says hello!`));

app.get("/app1", (req, res) => res.send(`appid: ${appId} app1 page: says hello!`));

app.get("/app2", (req, res) => res.send(`appid: ${appId} app2 page: says hello!`));

// Never reached through HAProxy, which denies /admin with a 403.
app.get("/admin", (req, res) =>
  res.send(`appid: ${appId} ADMIN page: very few people should see this`),
);

// Responds after 50 to 800 ms, so the latency panels have something to show.
app.get("/api/slow", (req, res) => {
  const delayMs = 50 + Math.floor(Math.random() * 750);
  setTimeout(() => res.json({ appId, delayMs }), delayMs);
});

// Fails 20% of the time, so the error panels have something to show.
app.get("/api/flaky", (req, res) => {
  if (Math.random() < 0.2) {
    res.status(500).json({ appId, error: "simulated failure" });
    return;
  }
  res.json({ appId, ok: true });
});

const server = app.listen(port, () => console.log(`${appId} is listening on ${port}`));

// Docker sends SIGTERM on `docker compose down`. Close cleanly instead of
// waiting 10 seconds for SIGKILL.
process.on("SIGTERM", () => server.close(() => process.exit(0)));
