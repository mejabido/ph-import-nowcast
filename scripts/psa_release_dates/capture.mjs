#!/usr/bin/env node
// Capture PSA monthly merchandise trade release listing and detail pages.
//
// Saves raw HTML together with URL, capture time, and SHA-256. Uses a real,
// headful Chrome session through the DevTools Protocol. Attach to an existing
// Chrome via PSA_CDP_URL (default http://127.0.0.1:9222), or let the script
// launch Chrome for Testing with a temporary profile. If Cloudflare presents a
// challenge, solve it in the browser window; the script waits and does not
// attempt to bypass the challenge.

import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';

const ROOT = path.resolve(import.meta.dirname, '../..');
const RAW_DIR = process.env.PSA_RAW_DIR
  ? path.resolve(process.env.PSA_RAW_DIR)
  : path.join(ROOT, 'data/raw/ph-import-data/psa-monthly-releases');
const LISTING_DIR = path.join(RAW_DIR, 'listing');
const DETAIL_DIR = path.join(RAW_DIR, 'detail');
const INDEX_PATH = path.join(RAW_DIR, 'capture_index.csv');

const BASE_URL = 'https://psa.gov.ph';
const LISTING_URL = `${BASE_URL}/statistics/export-import/monthly/index`;
const WINDOW_START = '2019-01-01';
const WINDOW_END = '2026-12-31';
const DELAY_MS = Number(process.env.PSA_CAPTURE_DELAY_MS ?? 1500);
const CHALLENGE_TIMEOUT_MS = 120_000;

const CDP_URL = process.env.PSA_CDP_URL ?? 'http://127.0.0.1:9222';

function findChrome() {
  const candidates = [
    process.env.PSA_CHROME_PATH,
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    '/Applications/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing',
  ];
  const cacheDir = path.join(os.homedir(), 'Library/Caches/ms-playwright');
  if (fs.existsSync(cacheDir)) {
    for (const entry of fs.readdirSync(cacheDir)) {
      if (!entry.startsWith('chromium-')) continue;
      for (const arch of ['chrome-mac-arm64', 'chrome-mac']) {
        candidates.push(
          path.join(
            cacheDir,
            entry,
            arch,
            'Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing',
          ),
        );
      }
    }
  }
  return candidates.find((p) => p && fs.existsSync(p));
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

async function cdpAvailable(url) {
  try {
    const r = await fetch(`${url}/json/version`);
    return r.ok;
  } catch {
    return false;
  }
}

async function launchChrome() {
  const chromePath = findChrome();
  if (!chromePath) {
    throw new Error(
      'Chrome not found. Set PSA_CHROME_PATH, or start Chrome with ' +
        '--remote-debugging-port=9222 and set PSA_CDP_URL.',
    );
  }
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'psa-chrome-'));
  const child = spawn(
    chromePath,
    [
      '--remote-debugging-port=9222',
      `--user-data-dir=${profile}`,
      '--no-first-run',
      '--no-default-browser-check',
      'about:blank',
    ],
    { stdio: 'ignore', detached: true },
  );
  child.unref();
  for (let i = 0; i < 60; i++) {
    if (await cdpAvailable('http://127.0.0.1:9222')) return;
    await sleep(500);
  }
  throw new Error('Chrome started but DevTools port did not open.');
}

class CdpPage {
  constructor(wsUrl) {
    this.wsUrl = wsUrl;
    this.nextId = 1;
    this.pending = new Map();
  }

  async connect() {
    this.ws = new WebSocket(this.wsUrl);
    await new Promise((resolve, reject) => {
      this.ws.onopen = resolve;
      this.ws.onerror = reject;
    });
    this.ws.addEventListener('message', (ev) => {
      const msg = JSON.parse(ev.data);
      if (msg.id && this.pending.has(msg.id)) {
        const resolve = this.pending.get(msg.id);
        this.pending.delete(msg.id);
        resolve(msg);
      }
    });
  }

  send(method, params = {}) {
    return new Promise((resolve) => {
      const id = this.nextId++;
      this.pending.set(id, resolve);
      this.ws.send(JSON.stringify({ id, method, params }));
    });
  }

  async evaluate(expression) {
    const r = await this.send('Runtime.evaluate', {
      expression,
      returnByValue: true,
    });
    return r.result?.result?.value;
  }

  async navigateAndWait(url) {
    await this.send('Page.navigate', { url });
    const deadline = Date.now() + CHALLENGE_TIMEOUT_MS;
    let html = '';
    let warned = false;
    while (Date.now() < deadline) {
      await sleep(1000);
      html = (await this.evaluate('document.documentElement.outerHTML')) ?? '';
      if (html.includes('Just a moment')) {
        if (!warned) {
          console.error(
            'Cloudflare challenge detected. Solve it in the browser window; waiting...',
          );
          warned = true;
        }
        continue;
      }
      if (html.includes('</body>')) return html;
    }
    throw new Error(`Timed out waiting for page: ${url}`);
  }

  close() {
    this.ws?.close();
  }
}

async function getPage() {
  if (!(await cdpAvailable(CDP_URL))) {
    console.error('CDP not available; launching Chrome for Testing...');
    await launchChrome();
  }
  const targets = await (await fetch(`${CDP_URL}/json/list`)).json();
  let page = targets.find(
    (t) => t.type === 'page' && t.url.includes('psa.gov.ph'),
  );
  if (!page) {
    page = targets.find((t) => t.type === 'page');
  }
  if (!page) {
    const created = await (
      await fetch(`${CDP_URL}/json/new?about:blank`, { method: 'PUT' })
    ).json();
    page = created;
  }
  const cdp = new CdpPage(page.webSocketDebuggerUrl);
  await cdp.connect();
  return cdp;
}

function sha256(text) {
  return crypto.createHash('sha256').update(text, 'utf8').digest('hex');
}

function parseListing(html) {
  const items = [];
  for (const chunk of html.split('<div class="item">').slice(1)) {
    const titleMatch = chunk.match(
      /<h4 class="field-content"><a href="([^"]+)">\s*([\s\S]*?)\s*<\/a>/,
    );
    if (!titleMatch) continue;
    const dateMatch = chunk.match(/<time datetime="([^"]+)"/);
    if (!dateMatch) continue;
    items.push({
      nodeUrl: titleMatch[1].startsWith('http')
        ? titleMatch[1]
        : `${BASE_URL}${titleMatch[1]}`,
      nodeId: titleMatch[1].split('/').pop(),
      title: titleMatch[2].replace(/<[^>]+>|\s+/g, ' ').trim(),
      releaseDate: dateMatch[1].slice(0, 10),
    });
  }
  return items;
}

async function main() {
  fs.mkdirSync(LISTING_DIR, { recursive: true });
  fs.mkdirSync(DETAIL_DIR, { recursive: true });
  const cdp = await getPage();
  const capturedAt = () => new Date().toISOString();
  const rows = [];

  const save = async (kind, file, url, html) => {
    fs.writeFileSync(file, html);
    rows.push({
      kind,
      url,
      file: path.relative(ROOT, file),
      captured_at: capturedAt(),
      sha256: sha256(html),
    });
  };

  // 1. Listing pages: walk newest to oldest until the window start is crossed.
  const listings = [];
  for (let p = 0; p < 60; p++) {
    const url = `${LISTING_URL}?page=${p}`;
    console.error(`listing page ${p}`);
    const html = await cdp.navigateAndWait(url);
    const file = path.join(
      LISTING_DIR,
      `listing_page_${String(p).padStart(3, '0')}.html`,
    );
    await save('listing', file, url, html);
    const items = parseListing(html);
    listings.push(...items);
    if (items.length === 0) break;
    const oldest = items.map((x) => x.releaseDate).sort()[0];
    if (oldest < WINDOW_START) break;
    await sleep(DELAY_MS);
  }

  // 2. Detail pages for releases whose calendar release date is in window.
  const seen = new Set();
  const details = listings.filter((x) => {
    if (seen.has(x.nodeId)) return false;
    seen.add(x.nodeId);
    return x.releaseDate >= WINDOW_START && x.releaseDate <= WINDOW_END;
  });
  details.sort((a, b) => a.releaseDate.localeCompare(b.releaseDate));
  for (const item of details) {
    const file = path.join(DETAIL_DIR, `detail_${item.nodeId}.html`);
    if (fs.existsSync(file) && !process.env.PSA_CAPTURE_REFRESH) {
      const html = fs.readFileSync(file, 'utf8');
      rows.push({
        kind: 'detail',
        url: item.nodeUrl,
        file: path.relative(ROOT, file),
        captured_at: 'reused',
        sha256: sha256(html),
      });
      continue;
    }
    console.error(`detail ${item.nodeId} (${item.releaseDate})`);
    const html = await cdp.navigateAndWait(item.nodeUrl);
    await save('detail', file, item.nodeUrl, html);
    await sleep(DELAY_MS);
  }

  const header = 'kind,url,file,captured_at,sha256';
  const body = rows
    .map((r) =>
      [r.kind, r.url, r.file, r.captured_at, r.sha256]
        .map((v) => `"${String(v).replaceAll('"', '""')}"`)
        .join(','),
    )
    .join('\n');
  fs.writeFileSync(INDEX_PATH, `${header}\n${body}\n`);
  console.error(
    `Saved ${rows.filter((r) => r.kind === 'listing').length} listing pages and ` +
      `${rows.filter((r) => r.kind === 'detail').length} detail pages to ${RAW_DIR}`,
  );
  cdp.close();
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
