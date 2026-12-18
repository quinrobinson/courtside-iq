// Feedback relay - local-first LF17 (PR 2)
//
// The app's Send Feedback form posts here; this Worker opens an issue in the
// PRIVATE repo quinrobinson/courtside-iq-feedback. It exists so the GitHub
// token never ships inside the app, where anyone could pull it out.
//
// WHAT IT KEEPS: nothing. No storage, no logs of message text. It forwards one
// message to GitHub and forgets it.
//
// WHAT A PARENT SENDS: a category (Bug, Idea, Question, Other), the message,
// the app version, the platform, and a random install id the phone made up
// (no account, no name, no device identifier). The install id only lets the
// rate limit tell phones apart and lets two notes from one phone be grouped.
//
// Secrets (set with `wrangler secret put`, never in this file):
//   GITHUB_TOKEN  fine-grained token: Issues read/write on that one repo only

export interface Env {
  GITHUB_TOKEN: string;
  PER_INSTALL: RateLimit;
}

interface RateLimit {
  limit(options: { key: string }): Promise<{ success: boolean }>;
}

const REPO = 'quinrobinson/courtside-iq-feedback';
const CATEGORIES = ['Bug', 'Idea', 'Question', 'Other'] as const;
const MAX_MESSAGE = 4000;

type Category = (typeof CATEGORIES)[number];

export interface Feedback {
  category: Category;
  message: string;
  appVersion: string;
  platform: string;
  installId: string;
}

/** Checks and tidies the body. Returns null for anything malformed. */
export function parseFeedback(body: unknown): Feedback | null {
  if (typeof body !== 'object' || body === null) return null;
  const b = body as Record<string, unknown>;
  const str = (v: unknown, max: number) =>
    typeof v === 'string' ? v.trim().slice(0, max) : '';

  const category = str(b.category, 20) as Category;
  const message = typeof b.message === 'string' ? b.message.trim() : '';
  const installId = str(b.installId, 64);
  if (!CATEGORIES.includes(category)) return null;
  if (message.length === 0 || message.length > MAX_MESSAGE) return null;
  if (!/^[A-Za-z0-9-]{8,64}$/.test(installId)) return null;

  return {
    category,
    message,
    appVersion: str(b.appVersion, 40) || 'unknown',
    platform: str(b.platform, 20) || 'unknown',
    installId,
  };
}

/** The issue a note becomes. Exported for the tests. */
export function issueFor(f: Feedback): {
  title: string;
  body: string;
  labels: string[];
} {
  const firstLine = f.message.split('\n')[0];
  const short =
    firstLine.length > 60 ? `${firstLine.slice(0, 57).trimEnd()}...` : firstLine;
  return {
    title: `${f.category}: ${short}`,
    body: [
      f.message,
      '',
      '---',
      `Category: ${f.category}`,
      `App: ${f.appVersion} (${f.platform})`,
      `Phone: ${f.installId.slice(0, 8)}`,
    ].join('\n'),
    labels: ['feedback', f.category.toLowerCase()],
  };
}

const json = (status: number, data: unknown) =>
  new Response(JSON.stringify(data), {
    status,
    headers: { 'content-type': 'application/json' },
  });

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    if (url.pathname !== '/feedback') return json(404, { error: 'not_found' });
    if (request.method !== 'POST') return json(405, { error: 'method' });

    let raw: unknown;
    try {
      raw = await request.json();
    } catch {
      return json(400, { error: 'bad_request' });
    }
    const feedback = parseFeedback(raw);
    if (!feedback) return json(400, { error: 'bad_request' });

    // A few notes a minute per phone is plenty for a person and stops a loop
    // or a script from flooding the repo.
    const { success } = await env.PER_INSTALL.limit({
      key: feedback.installId,
    });
    if (!success) return json(429, { error: 'slow_down' });

    const gh = await fetch(`https://api.github.com/repos/${REPO}/issues`, {
      method: 'POST',
      headers: {
        authorization: `Bearer ${env.GITHUB_TOKEN}`,
        accept: 'application/vnd.github+json',
        'x-github-api-version': '2022-11-28',
        'user-agent': 'courtside-iq-feedback-relay',
        'content-type': 'application/json',
      },
      body: JSON.stringify(issueFor(feedback)),
    });
    // GitHub's own error text never goes back to the phone.
    if (!gh.ok) return json(502, { error: 'upstream' });
    return json(202, { ok: true });
  },
};
