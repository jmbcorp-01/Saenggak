// The morning render, run by .github/workflows/promo-video.yml:
//   1. asks the promo agent for today's briefs (it writes the scripts if missing)
//   2. renders each brief into a vertical video with its poster and review frames
//   3. uploads them under photos/promo/videos/<id>/ in the photos bucket
//   4. tells the agent, which saves, reviews and scores each one
// Nothing is posted here. A video goes out only after an admin approves it on
// the console or, with auto-posting turned on there, when its score passes.
import { readFileSync } from 'node:fs';
import { mkdir, rm } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const VIDEO_PREFIX = 'photos/promo/videos/';

const TYPES = { '.mp4': 'video/mp4', '.jpg': 'image/jpeg' };

/** The keys a rendered video's files go to. */
export function keysFor(id, report) {
  const dir = `${VIDEO_PREFIX}${id}/`;
  return {
    videoKey: `${dir}video.mp4`,
    posterKey: `${dir}poster.jpg`,
    frameKeys: report.frames.map((_, k) => `${dir}frame-${k + 1}.jpg`),
  };
}

/**
 * [invoke] calls the promo agent with a payload and returns its answer,
 * [upload] puts one local file at a key, [render] is render.mjs's render.
 */
export async function runDaily({ invoke, upload, render, count, outDir, log = console.log }) {
  const { briefs = [] } = await invoke({ job: 'videoBriefs', count });
  log(`${briefs.length} brief(s) to render`);
  const results = [];
  for (const b of briefs) {
    const dir = path.join(outDir, b.id);
    try {
      await mkdir(dir, { recursive: true });
      const report = await render({ template: b.template, data: b.data, outDir: dir, id: 'v' });
      const keys = keysFor(b.id, report);
      const files = [
        [report.video, keys.videoKey],
        [report.poster, keys.posterKey],
        ...report.frames.map((f, k) => [f, keys.frameKeys[k]]),
      ];
      for (const [file, key] of files) {
        await upload(path.join(dir, file), key, TYPES[path.extname(file)] ?? 'application/octet-stream');
      }
      const checks = {
        durationS: report.durationS,
        width: report.width,
        height: report.height,
        hasAudio: report.hasAudio,
        bytes: report.bytes,
        problems: report.problems,
      };
      const answer = await invoke({ job: 'videoRendered', result: { id: b.id, ...keys, checks } });
      log(`${b.id} ${b.template}: score ${answer.score ?? '-'}${answer.auto ? ', approved on its own' : ''}`);
      results.push({ id: b.id, ...answer });
    } catch (e) {
      const message = e instanceof Error ? e.message : String(e);
      log(`${b.id} ${b.template} failed: ${message}`);
      await invoke({ job: 'videoRendered', result: { id: b.id, error: message.slice(0, 500) } }).catch(() => {});
      results.push({ id: b.id, error: message });
    } finally {
      await rm(dir, { recursive: true, force: true }).catch(() => {});
    }
  }
  return results;
}

// ---- Command line: node daily.mjs [--count 2] [--stack Saenggak] ----

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const arg = (name, fallback) => {
    const i = process.argv.indexOf(`--${name}`);
    return i > 0 ? process.argv[i + 1] : fallback;
  };
  const { CloudFormationClient, DescribeStacksCommand } = await import('@aws-sdk/client-cloudformation');
  const { LambdaClient, InvokeCommand } = await import('@aws-sdk/client-lambda');
  const { S3Client, PutObjectCommand } = await import('@aws-sdk/client-s3');
  const { chromium } = await import('playwright');
  const { render } = await import('./render.mjs');

  const stack = arg('stack', 'Saenggak');
  const out = await new CloudFormationClient({}).send(new DescribeStacksCommand({ StackName: stack }));
  const outputs = Object.fromEntries((out.Stacks?.[0]?.Outputs ?? []).map((o) => [o.OutputKey, o.OutputValue]));
  const fn = outputs.PromoAgentFunction;
  const bucket = outputs.PhotoBucket;
  if (!fn || !bucket) throw new Error(`stack ${stack} has no PromoAgentFunction or PhotoBucket output; deploy first`);

  const lambda = new LambdaClient({});
  const s3 = new S3Client({});
  const invoke = async (payload) => {
    const r = await lambda.send(new InvokeCommand({ FunctionName: fn, Payload: Buffer.from(JSON.stringify(payload)) }));
    const text = r.Payload ? Buffer.from(r.Payload).toString('utf8') : '{}';
    if (r.FunctionError) throw new Error(`promo agent: ${text.slice(0, 500)}`);
    return JSON.parse(text || '{}');
  };
  const upload = (file, key, type) =>
    s3.send(
      new PutObjectCommand({
        Bucket: bucket,
        Key: key,
        Body: readFileSync(file),
        ContentType: type,
        CacheControl: 'public, max-age=31536000, immutable',
      }),
    );

  const count = Number(arg('count', '2'));
  const results = await runDaily({
    invoke,
    upload,
    render: (o) => render({ chromium, ...o }),
    count: Number.isInteger(count) ? count : 2,
    outDir: path.resolve(arg('out', 'out')),
  });
  console.log(JSON.stringify(results, null, 2));
  if (results.length > 0 && results.every((r) => r.error)) process.exit(1);
}
