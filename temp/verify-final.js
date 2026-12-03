const { chromium } = require('playwright-core');
const EXE = '/run/current-system/sw/bin/google-chrome';
const BASE = 'http://192.168.178.82:8123';

(async () => {
  const browser = await chromium.launch({ executablePath: EXE, headless: true, args: ['--no-sandbox', '--autoplay-policy=no-user-gesture-required'] });
  const page = await browser.newPage({ viewport: { width: 1400, height: 900 } });
  await page.goto(BASE, { waitUntil: 'domcontentloaded', timeout: 30000 });
  await page.waitForTimeout(3000);
  if (await page.locator('input[name="username"]').count()) {
    await page.fill('input[name="username"]', 'chuu');
    await page.fill('input[name="password"]', 'Gq55upPXKOzBa7NCZN');
    await page.keyboard.press('Enter');
    await page.waitForTimeout(6000);
  }
  // All cameras view
  await page.goto(BASE + '/cameras/all', { waitUntil: 'domcontentloaded' });
  await page.waitForTimeout(25000);
  await page.screenshot({ path: '/tmp/opencode/all-view.png' });
  // Control view, scrolled to eric (bottom)
  await page.goto(BASE + '/cameras/control', { waitUntil: 'domcontentloaded' });
  await page.waitForTimeout(25000);
  await page.evaluate(() => window.scrollTo(0, document.body.scrollHeight));
  await page.waitForTimeout(8000);
  await page.screenshot({ path: '/tmp/opencode/control-bottom.png' });
  console.log('screenshots saved');
  await browser.close();
})().catch(e => { console.error('FATAL', e.message); process.exit(1); });
