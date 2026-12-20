// Run with: npm test (Node 22+, no install needed)
import { test } from 'node:test';
import assert from 'node:assert/strict';
import worker, { issueFor, parseFeedback } from '../src/index.ts';

const good = {
  category: 'Bug',
  message: 'The games list did not refresh after I deleted a game.',
  appVersion: '2.2.0 (310)',
  platform: 'ios',
  installId: 'a1b2c3d4-e5f6-7890-abcd-ef0123456789',
};

test('accepts a well-formed note and trims it', () => {
  const f = parseFeedback({ ...good, message: '  hi there  ' });
  assert.equal(f?.message, 'hi there');
});

test('refuses unknown categories, empty or huge messages, odd ids', () => {
  assert.equal(parseFeedback({ ...good, category: 'Spam' }), null);
  assert.equal(parseFeedback({ ...good, message: '   ' }), null);
  assert.equal(parseFeedback({ ...good, message: 'x'.repeat(4001) }), null);
  assert.equal(parseFeedback({ ...good, installId: 'short' }), null);
  assert.equal(parseFeedback({ ...good, installId: 'has spaces in it ok' }), null);
  assert.equal(parseFeedback(null), null);
});

test('the issue carries category, version, platform, a short phone id', () => {
  const issue = issueFor(parseFeedback(good)!);
  assert.match(issue.title, /^Bug: The games list did not refresh/);
  assert.ok(issue.title.length <= 66);
  assert.match(issue.body, /App: 2\.2\.0 \(310\) \(ios\)/);
  assert.match(issue.body, /Phone: a1b2c3d4$/);
  assert.ok(!issue.body.includes(good.installId));
  assert.deepEqual(issue.labels, ['feedback', 'bug']);
});

function env(allow = true) {
  const calls: unknown[] = [];
  return {
    calls,
    env: {
      GITHUB_TOKEN: 'test-token',
      PER_INSTALL: { limit: async () => ({ success: allow }) },
    },
  };
}

function post(body: unknown, path = '/feedback') {
  return new Request(`https://relay.test${path}`, {
    method: 'POST',
    body: JSON.stringify(body),
  });
}

test('opens one issue and answers 202 without echoing anything', async () => {
  const { env: e } = env();
  const sent: { url: string; init: RequestInit }[] = [];
  globalThis.fetch = (async (url: string, init: RequestInit) => {
    sent.push({ url, init });
    return new Response('{}', { status: 201 });
  }) as typeof fetch;
  const res = await worker.fetch(post(good), e as never);
  assert.equal(res.status, 202);
  assert.equal(sent.length, 1);
  assert.match(sent[0].url, /repos\/quinrobinson\/courtside-iq-feedback\/issues$/);
});

test('a phone over the limit is told to slow down and nothing is sent', async () => {
  const { env: e } = env(false);
  let sent = 0;
  globalThis.fetch = (async () => {
    sent++;
    return new Response('{}', { status: 201 });
  }) as unknown as typeof fetch;
  const res = await worker.fetch(post(good), e as never);
  assert.equal(res.status, 429);
  assert.equal(sent, 0);
});

test('a GitHub failure is a 502 with no GitHub text', async () => {
  const { env: e } = env();
  globalThis.fetch = (async () =>
    new Response('Bad credentials token=abc', { status: 401 })) as unknown as typeof fetch;
  const res = await worker.fetch(post(good), e as never);
  assert.equal(res.status, 502);
  assert.ok(!(await res.text()).includes('credentials'));
});

test('only POST /feedback is served', async () => {
  const { env: e } = env();
  assert.equal((await worker.fetch(post(good, '/other'), e as never)).status, 404);
  const get = new Request('https://relay.test/feedback');
  assert.equal((await worker.fetch(get, e as never)).status, 405);
});
