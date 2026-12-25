// Scripted admin-console walkthrough (Playwright + installed Microsoft Edge).
// Runs against the isolated demo stack (admin on 127.0.0.1:4210 -> demo API on 8082).
// Credentials are read from .demo-credentials and never printed. Only read-only views are used:
// no record is saved, edited or deleted (dialogs are opened and cancelled).
const { chromium } = require('playwright-core');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const OUT = path.join(ROOT, 'Screenshots', 'Admin');
const WORK = path.join(__dirname, '_work');
const BASE = 'http://127.0.0.1:4210';
fs.mkdirSync(OUT, { recursive: true });
fs.mkdirSync(WORK, { recursive: true });

function creds() {
  const out = {};
  for (const line of fs.readFileSync(path.join(__dirname, '.demo-credentials'), 'utf8').split('\n')) {
    const i = line.indexOf('=');
    if (i > 0) out[line.slice(0, i).trim()] = line.slice(i + 1).trim();
  }
  return out;
}

function base32Decode(s) {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  let bits = '';
  for (const ch of s.replace(/=+$/, '').replace(/\s+/g, '').toUpperCase()) bits += alphabet.indexOf(ch).toString(2).padStart(5, '0');
  const bytes = [];
  for (let i = 0; i + 8 <= bits.length; i += 8) bytes.push(parseInt(bits.slice(i, i + 8), 2));
  return Buffer.from(bytes);
}

function totp(secret, offset = 0) {
  const counter = Math.floor(Date.now() / 1000 / 30) + offset;
  const buf = Buffer.alloc(8);
  buf.writeBigUInt64BE(BigInt(counter));
  const h = crypto.createHmac('sha1', base32Decode(secret)).update(buf).digest();
  const o = h[h.length - 1] & 0xf;
  const code = ((h[o] & 0x7f) << 24) | (h[o + 1] << 16) | (h[o + 2] << 8) | h[o + 3];
  return String(code % 1000000).padStart(6, '0');
}

const manifest = {};
const caps = [];
let t0 = 0;
const cap = (text) => caps.push([Math.round((Date.now() - t0) / 10) / 100, text]);

async function main() {
  const c = creds();
  const browser = await chromium.launch({ channel: 'msedge', headless: true });
  const context = await browser.newContext({
    viewport: { width: 1920, height: 1080 },
    deviceScaleFactor: 1,
    recordVideo: { dir: path.join(WORK, 'admin_video'), size: { width: 1920, height: 1080 } },
  });
  await context.addInitScript(() => {
    const css = `#demo-cursor{position:fixed;z-index:2147483647;width:26px;height:26px;margin:-13px 0 0 -13px;border:3px solid #e5484d;border-radius:50%;background:rgba(229,72,77,.18);pointer-events:none;left:-50px;top:-50px;transition:transform .12s}
#demo-cursor.down{transform:scale(1.7);background:rgba(229,72,77,.4)}
html[data-demo-hide] #demo-cursor{display:none}`;
    window.addEventListener('DOMContentLoaded', () => {
      const st = document.createElement('style'); st.textContent = css; document.head.appendChild(st);
      const el = document.createElement('div'); el.id = 'demo-cursor'; document.body.appendChild(el);
      addEventListener('mousemove', (e) => { el.style.left = e.clientX + 'px'; el.style.top = e.clientY + 'px'; }, true);
      addEventListener('mousedown', () => el.classList.add('down'), true);
      addEventListener('mouseup', () => el.classList.remove('down'), true);
    });
  });
  const page = await context.newPage();
  t0 = Date.now();
  const hclick = async (loc) => {
    await loc.scrollIntoViewIfNeeded();
    const b = await loc.boundingBox();
    await page.mouse.move(b.x + b.width / 2, b.y + b.height / 2, { steps: 18 });
    await page.waitForTimeout(450);
    await page.mouse.down();
    await page.waitForTimeout(120);
    await page.mouse.up();
  };
  const typeInto = async (sel, text, delay = 70) => {
    await hclick(page.locator(sel));
    await page.locator(sel).fill('');
    await page.locator(sel).pressSequentially(text, { delay });
  };

  let n = 0;
  const snap = async (name, desc) => {
    n += 1;
    const file = `${String(n).padStart(2, '0')}_${name}.png`;
    await page.waitForTimeout(2600);
    await page.evaluate(() => document.documentElement.setAttribute('data-demo-hide', '1'));
    await page.screenshot({ path: path.join(OUT, file) });
    await page.evaluate(() => document.documentElement.removeAttribute('data-demo-hide'));
    manifest[`Admin/${file}`] = { description: desc, url: new URL(page.url()).pathname };
    console.log('  shot', file, '-', desc);
  };
  const nav = async (label, text = label) => {
    await hclick(page.locator('nav[aria-label="Admin navigation"] a', { hasText: new RegExp(`^\\s*${label}\\s*$`) }));
    cap(text);
    await page.waitForLoadState('networkidle').catch(() => {});
    await page.waitForTimeout(1200);
  };
  const step = async (label, fn) => {
    try { await fn(); } catch (e) { console.log(`  !! step '${label}' failed: ${String(e.message).slice(0, 200)}`); }
  };

  await page.goto(`${BASE}/login`);
  await page.waitForSelector('#email');
  cap('Open the administrator console');
  await snap('login', 'Administrator sign in');

  cap('Sign in with the demo administrator account');
  await typeInto('#email', c.DEMO_ADMIN_EMAIL);
  await typeInto('#password', c.DEMO_ADMIN_PASSWORD);
  await snap('login_filled', 'Credentials entered (password is masked)');
  await hclick(page.locator('button.submit-button'));

  await page.waitForSelector('#mfa-code');
  cap('Second factor: authenticator code');
  await snap('mfa_challenge', 'Authenticator (MFA) code prompt');
  await typeInto('#mfa-code', totp(c.DEMO_ADMIN_MFA_SECRET), 110);
  await hclick(page.locator('button.submit-button'));
  try {
    await page.waitForURL('**/dashboard', { timeout: 15000 });
  } catch {
    // clock skew at a 30 s boundary: retry with the neighbouring window
    await page.fill('#mfa-code', totp(c.DEMO_ADMIN_MFA_SECRET, 1));
    await page.click('button.submit-button');
    await page.waitForURL('**/dashboard', { timeout: 15000 });
  }
  await page.waitForLoadState('networkidle').catch(() => {});
  cap('Overview dashboard');
  await snap('overview', 'Overview dashboard');

  await nav('Workers');
  await snap('workers', 'Workers list');
  await step('worker search', async () => {
    cap('Search workers');
    await typeInto('input[name="search"]', 'Ravi');
    await page.keyboard.press('Enter');
    await page.waitForTimeout(1500);
    await snap('workers_search', 'Workers filtered by search text "Ravi"');
    await page.fill('input[name="search"]', '');
    await page.keyboard.press('Enter');
    await page.waitForTimeout(1000);
  });

  await nav('Business users');
  await snap('business_users', 'Business users list');

  await nav('Skills');
  await snap('skills', 'Skills catalogue');
  await step('skill dialog', async () => {
    await hclick(page.locator('button.edit').first());
    await page.waitForSelector('[role="dialog"]');
    cap('Skill details dialog (closed without saving)');
    await snap('skill_edit_dialog', 'Skill edit dialog (opened, not saved)');
    await hclick(page.locator('[role="dialog"] button', { hasText: 'Cancel' }));
    await page.waitForTimeout(600);
  });

  await nav('Subscriptions');
  await snap('subscriptions', 'Subscriptions list');

  await nav('Payments');
  await snap('payments', 'Payments list');

  await nav('Plans');
  await snap('plans', 'Subscription plans');
  await step('plan dialog', async () => {
    await hclick(page.locator('button.edit').first());
    await page.waitForSelector('[role="dialog"]');
    cap('Plan details dialog (closed without saving)');
    await snap('plan_edit_dialog', 'Plan edit dialog (opened, not saved)');
    await hclick(page.locator('[role="dialog"] button', { hasText: 'Cancel' }));
    await page.waitForTimeout(600);
  });

  await nav('Audit logs');
  await snap('audit_logs', 'Audit logs');

  await step('sign out', async () => {
    cap('Sign out');
    await hclick(page.locator('button[aria-label="Sign out"]'));
    await page.waitForSelector('#email', { timeout: 10000 });
    await snap('after_sign_out', 'Back at the sign-in screen after signing out');
  });

  const duration = Math.round((Date.now() - t0) / 10) / 100;
  const video = page.video();
  await context.close();
  await browser.close();
  const webm = await video.path();
  fs.writeFileSync(path.join(WORK, 'Admin_Demo.parts.json'), JSON.stringify([{ file: webm, duration, caps }], null, 1));
  const mpath = path.join(WORK, 'manifest_admin.json');
  fs.writeFileSync(mpath, JSON.stringify(manifest, null, 1));
  console.log('admin run complete; video', webm);
}

main().catch((e) => { console.error(e); process.exit(1); });
