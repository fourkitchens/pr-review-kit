#!/usr/bin/env node
// Checks pages on a PR's preview site and compares them with a base site.
//
// Usage: node preview-check.mjs /path [/path ...] [--logged-in /path ...]
//        node preview-check.mjs --login <one-time login URL>
//
// Reads config.json next to this script, written by the review workflow:
//   { "previewUrl": "https://pr-12-site.pantheonsite.io",
//     "baseUrl": "https://dev-site.pantheonsite.io",   (optional)
//     "outDir": "/abs/path/.claude-review/preview" }
//
// For each path, on the preview and on the base: HTTP status, PHP and Drupal
// error messages in the page, console errors, failed requests to the same site,
// and serious or critical accessibility issues (axe-core, WCAG 2.x A and AA).
// It also measures layout problems: a page wider than the window, and images
// that didn't load. It saves a full-page screenshot of every preview page and
// writes report.md and report.json to outDir; report.md links a screenshot only
// when the page has something new that can show on it. Anything also found on
// the base is listed apart, as not caused by the PR.
//
// Only paths on the preview site are visited: each argument must start with
// a single "/". "/" is always checked. At most 9 paths.
//
// Logged in: the workflow runs --login with a one-time login link (drush uli)
// before the review. It saves the session next to this script, and paths after
// --logged-in are then checked with it, on the preview only: the base site
// isn't logged in to, so everything found there is listed.

import { createHash } from 'node:crypto';
import { existsSync, readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { chromium } from 'playwright';
import AxeBuilder from '@axe-core/playwright';

const MAX_PATHS = 9;
const PAGE_TIMEOUT = 60_000;
const ERROR_TEXT = [
  /The website encountered an unexpected error/i,
  /\b(Fatal error|Parse error|Warning|Notice|Deprecated)\b: .{0,300}? in \S+ on line \d+/,
  /\b(Error|Exception|TypeError)\b: .{0,300}? in [^\s]+\.(php|module|inc|theme)\b/,
];

const scriptDir = dirname(fileURLToPath(import.meta.url));
const LOGIN_STATE = join(scriptDir, 'login-state.json');
const config = JSON.parse(readFileSync(join(scriptDir, 'config.json'), 'utf8'));
const preview = new URL(config.previewUrl);
const base = config.baseUrl ? new URL(config.baseUrl) : null;

if (process.argv[2] === '--login') {
  await logIn(process.argv[3]);
  process.exit(0);
}
mkdirSync(config.outDir, { recursive: true });

const loginReady = existsSync(LOGIN_STATE);
const checks = [{ path: '/', loggedIn: false }];
const notLoggedIn = [];
let loggedIn = false;
for (const arg of process.argv.slice(2)) {
  if (arg === '--logged-in') {
    loggedIn = true;
  } else if (!/^\/(?!\/)[^\s]*$/.test(arg)) {
    console.error(`Skipped "${arg}": a path must start with a single "/".`);
  } else if (loggedIn && !loginReady) {
    notLoggedIn.push(arg);
  } else if (!checks.some((c) => c.path === arg && c.loggedIn === loggedIn)) {
    checks.push({ path: arg, loggedIn });
  }
}
if (checks.length > MAX_PATHS) {
  console.error(`Checking the first ${MAX_PATHS} paths only.`);
  checks.length = MAX_PATHS;
}

// Opens the one-time login link and saves the session for --logged-in paths.
// Prints the session's ID as Drupal stores it, so the workflow can end that
// session (and only that one) after the review.
async function logIn(loginUrl) {
  const url = new URL(loginUrl);
  if (url.host !== preview.host) throw new Error(`The login link isn't on ${preview.host}.`);
  const browser = await chromium.launch();
  const context = await browser.newContext();
  const page = await context.newPage();
  await page.goto(url.toString(), { waitUntil: 'load', timeout: PAGE_TIMEOUT });
  // Older Drupal versions show a "Log in" button before using the link.
  const button = page.locator('form#user-pass-reset input[type=submit], form#user-pass-reset button[type=submit]');
  if (await button.count()) {
    await Promise.all([page.waitForLoadState('load'), button.first().click()]);
  }
  const session = (await context.cookies(preview.origin)).find((c) => /^S?SESS[0-9a-f]+$/.test(c.name));
  if (!session) throw new Error(`The login link didn't log in (ended on ${new URL(page.url()).pathname}).`);
  await context.storageState({ path: LOGIN_STATE });
  await browser.close();
  // Crypt::hashBase64(): base64url of the SHA-256, without padding.
  console.log(createHash('sha256').update(session.value).digest('base64url'));
}

// Messages differ between sites only by host; compare them without it. A site
// can redirect to another host (live to its own domain), so both are replaced.
const normalize = (text, hosts) =>
  hosts.reduce((t, h) => t.split(h).join('<host>'), text).replace(/\s+/g, ' ').trim().slice(0, 300);
// Errors that depend on the domain, not the code: third-party services that
// only accept requests from the production domain.
const ENVIRONMENT_ONLY = /blocked by CORS policy|ERR_BLOCKED_BY_RESPONSE|ERR_NAME_NOT_RESOLVED/;

async function checkPage(browser, site, { path, loggedIn }, screenshot) {
  const url = new URL(path, site).toString();
  const context = await browser.newContext({
    viewport: { width: 1280, height: 800 },
    storageState: loggedIn ? LOGIN_STATE : undefined,
  });
  const page = await context.newPage();
  const result = { url, status: null, errors: [], console: [], environmentOnly: [], failedRequests: [], a11y: [], layout: [] };
  const rawConsole = [];
  const hosts = () => [...new Set([site.host, new URL(page.url()).host])].filter(Boolean);
  page.on('console', (msg) => {
    if (msg.type() === 'error') rawConsole.push(msg.text());
  });
  page.on('pageerror', (err) => rawConsole.push(String(err.message || err)));
  page.on('response', (res) => {
    const resUrl = new URL(res.url());
    if (hosts().includes(resUrl.host) && res.status() >= 400 && res.request().resourceType() !== 'document') {
      result.failedRequests.push(`${res.status()} ${resUrl.pathname}`);
    }
  });
  try {
    const response = await page.goto(url, { waitUntil: 'load', timeout: PAGE_TIMEOUT });
    result.status = response ? response.status() : null;
    await page.waitForLoadState('networkidle', { timeout: 10_000 }).catch(() => {});
    // Drupal adds this class to <body> for every logged-in user.
    if (loggedIn && !(await page.locator('body.user-logged-in').count())) {
      result.errors.push('Not logged in: the page loaded without the login session.');
    }
    const text = await page.locator('body').innerText({ timeout: 10_000 }).catch(() => '');
    for (const pattern of ERROR_TEXT) {
      const match = text.match(pattern);
      if (match) result.errors.push(normalize(match[0], hosts()));
    }
    // Layout problems that can be measured without looking at the page.
    result.layout = await page.evaluate(() => {
      const found = [];
      const width = document.documentElement.scrollWidth;
      if (width > window.innerWidth + 1) {
        found.push({ id: 'overflow', text: `The page is wider than the window (${width}px in ${window.innerWidth}px), so it scrolls sideways.` });
      }
      const broken = [...document.images].filter((img) => img.complete && img.currentSrc && img.naturalWidth === 0).length;
      if (broken) found.push({ id: 'broken-images', text: `${broken} image(s) didn't load.` });
      return found;
    });
    const axe = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa']).analyze();
    result.a11y = axe.violations
      .filter((v) => v.impact === 'serious' || v.impact === 'critical')
      .map((v) => ({ id: v.id, impact: v.impact, help: v.help, count: v.nodes.length, target: v.nodes[0]?.target.join(' ') }));
    if (screenshot) {
      const name = path === '/' ? 'home' : path.replace(/[^a-z0-9]+/gi, '-').replace(/^-|-$/g, '');
      result.screenshot = join(config.outDir, `${name}${loggedIn ? '-logged-in' : ''}.png`);
      await page.screenshot({ path: result.screenshot, fullPage: true });
    }
  } catch (err) {
    result.errors.push(`Could not load the page: ${normalize(String(err.message).split('\n')[0], [site.host])}`);
  }
  for (const text of rawConsole) {
    const message = normalize(text, hosts());
    (ENVIRONMENT_ONLY.test(message) ? result.environmentOnly : result.console).push(message);
  }
  result.environmentOnly = [...new Set(result.environmentOnly)];
  await context.close();
  return result;
}

// Splits what the preview shows into what's new and what the base shows too.
function compare(p, b) {
  const seen = (list, item) => b && list.includes(item);
  // Accessibility issues compare by rule: the number of elements depends on
  // content, which differs between the sites.
  const baseA11y = new Set((b?.a11y ?? []).map((v) => v.id));
  const isNewStatus = p.status === null || (p.status >= 400 && !(b && b.status === p.status));
  return {
    httpError: isNewStatus ? (p.status ?? 'no response') : null,
    errors: p.errors.filter((e) => !seen(b?.errors ?? [], e)),
    console: [...new Set(p.console)].filter((e) => !seen(b?.console ?? [], e)),
    failedRequests: [...new Set(p.failedRequests)].filter((r) => !seen(b?.failedRequests ?? [], r)),
    a11y: p.a11y.filter((v) => !b || !baseA11y.has(v.id)),
    layout: p.layout.filter((l) => !b || !b.layout.some((x) => x.id === l.id)),
    onBaseToo: b
      ? {
          console: [...new Set(p.console)].filter((e) => b.console.includes(e)).length,
          a11y: p.a11y.filter((v) => baseA11y.has(v.id)).length,
        }
      : null,
  };
}

const browser = await chromium.launch();
const pages = [];
for (const check of checks) {
  const [p, b] = await Promise.all([
    checkPage(browser, preview, check, true),
    base && !check.loggedIn ? checkPage(browser, base, check, false) : null,
  ]);
  pages.push({ ...check, preview: p, base: b, new: compare(p, b) });
}
await browser.close();

const lines = [
  '# Preview check',
  '',
  `Preview: ${preview.origin}` + (base ? ` · Base: ${base.origin}` : ' · No base site to compare with'),
  '',
  'Only issues the base site does not have are listed as new.',
];
if (notLoggedIn.length) {
  lines.push('', `Not checked, because the review can't log in to this site: ${notLoggedIn.join(', ')}`);
}
for (const { path, loggedIn: li, preview: p, base: b, new: n } of pages) {
  lines.push('', `## ${path}${li ? ' (logged in)' : ''}`, '', `- Status: preview ${p.status ?? 'no response'}` + (b ? `, base ${b.status ?? 'no response'}` : ''));
  if (li) lines.push('- Logged in, so not compared with the base: some of this may not be caused by the PR.');
  // Logged-in pages aren't compared, so nothing on them is known to be new.
  const label = (text) => (li ? text[0].toUpperCase() + text.slice(1) : `New ${text}`);
  if (n.httpError !== null) lines.push(`- **${label('HTTP error')}:** ${n.httpError}`);
  for (const e of n.errors) lines.push(`- **${label('error in the page')}:** ${e}`);
  for (const e of n.console) lines.push(`- ${label('console error')}: ${e}`);
  for (const r of n.failedRequests) lines.push(`- ${label('failed request')}: ${r}`);
  if (p.environmentOnly.length) {
    lines.push(`- Depends on the domain, not a finding: ${p.environmentOnly.length} console error(s), e.g. ${p.environmentOnly[0]}`);
  }
  for (const v of n.a11y) lines.push(`- ${label('accessibility issue')} (${v.impact}): ${v.id}, ${v.help}. ${v.count} element(s), first: \`${v.target}\``);
  for (const l of n.layout) lines.push(`- ${label('layout problem')}: ${l.text}`);
  // Something that can show on the page. Accessibility issues alone don't need
  // the screenshot.
  const visible = n.httpError !== null || n.errors.length || n.console.length || n.failedRequests.length || n.layout.length;
  if (!visible && !n.a11y.length) {
    lines.push(li ? '- Nothing found.' : '- Nothing new.');
  }
  if (n.onBaseToo && (n.onBaseToo.console || n.onBaseToo.a11y)) {
    lines.push(`- On the base too (not caused by this PR): ${n.onBaseToo.console} console error(s), ${n.onBaseToo.a11y} accessibility issue type(s).`);
  }
  // Every screenshot is saved for people; the review only opens the ones
  // listed here, to keep it short.
  if (p.screenshot && visible) lines.push(`- Screenshot: ${p.screenshot}`);
}
writeFileSync(join(config.outDir, 'report.md'), lines.join('\n') + '\n');
writeFileSync(join(config.outDir, 'report.json'), JSON.stringify(pages, null, 2) + '\n');
console.log(lines.join('\n'));
