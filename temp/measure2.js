const { chromium } = require('playwright-core');

const EXE = '/run/current-system/sw/bin/google-chrome';
const BASE = 'http://192.168.178.82:8123';
const USER = 'chuu';
const PASS = 'Gq55upPXKOzBa7NCZN';

function rxBytes() {
  const fs = require('fs');
  let total = 0;
  const lines = fs.readFileSync('/proc/net/dev', 'utf8').split('\n');
  for (const l of lines) {
    if (/lo:/.test(l)) continue;
    const m = l.match(/:\s*(\d+)/);
    if (m) total += parseInt(m[1]);
  }
  return total;
}

(async () => {
  const browser = await chromium.launch({
    executablePath: EXE,
    headless: true,
    args: ['--no-sandbox', '--autoplay-policy=no-user-gesture-required', '--use-fake-ui-for-media-stream'],
  });
  const page = await browser.newPage({ viewport: { width: 1400, height: 900 } });

  const wsFrames = [];
  page.on('websocket', (ws) => {
    ws.on('framereceived', (f) => {
      const p = f.payload && f.payload.toString().slice(0, 150);
      if (p && /webrtc|offer|answer|candidate|camera/.test(p)) wsFrames.push(p);
    });
  });

  // login
  await page.goto(BASE, { waitUntil: 'domcontentloaded', timeout: 30000 });
  await page.waitForTimeout(3000);
  if (await page.locator('input[name="username"]').count()) {
    await page.fill('input[name="username"]', USER);
    await page.fill('input[name="password"]', PASS);
    await page.keyboard.press('Enter');
    await page.waitForTimeout(6000);
  }

  await page.goto(BASE + '/cameras/control', { waitUntil: 'domcontentloaded' });
  await page.waitForTimeout(5000);

  const rx0 = rxBytes();
  console.log('=== sampling video elements (piercing shadow DOM) for 40s ===');
  for (let i = 0; i < 8; i++) {
    const vids = await page.evaluate(() => {
      const out = [];
      const walk = (root) => {
        for (const el of root.querySelectorAll('*')) {
          if (el.tagName === 'VIDEO') {
            let q = null;
            try { q = el.getVideoPlaybackQuality(); } catch (e) {}
            out.push({
              w: el.videoWidth, h: el.videoHeight, t: Math.round(el.currentTime * 10) / 10,
              ready: el.readyState, paused: el.paused,
              frames: q ? q.totalVideoFrames : null,
              dropped: q ? q.droppedVideoFrames : null,
            });
          }
          if (el.shadowRoot) walk(el.shadowRoot);
        }
      };
      walk(document);
      return out;
    });
    console.log(`t=${i * 5}s  videos=${vids.length}  ` + JSON.stringify(vids));
    await page.waitForTimeout(5000);
  }
  const rx1 = rxBytes();
  console.log(`\n=== network RX during window: ${((rx1 - rx0) / 1e6).toFixed(2)} MB total (all traffic) ===`);
  console.log('=== webrtc signaling frames (first 6) ===');
  wsFrames.slice(0, 6).forEach((f) => console.log('  ', f));
  await browser.close();
})().catch(e => { console.error('FATAL', e.message); process.exit(1); });
