#!/usr/bin/env node
// Upload a firmware DFU zip to Firebase Storage and write the manifest
// document to Firestore in one atomic-ish run. Invoked by
// scripts/publish-firmware.sh.
//
// Usage:
//   node scripts/firebase/publish.mjs \
//     --zip <path-to-zip> \
//     --storage-path firmware/dev/.../petrom.zip \
//     --manifest <path-to-manifest.json> \
//     --manifest-doc firmware/dev \
//     [--service-account <path-to-service-account.json>] \
//     [--dry-run]
//
// Auth resolution order for the service account JSON:
//   1. --service-account <path>
//   2. $GOOGLE_APPLICATION_CREDENTIALS
//   3. ./.firebase/service-account.json (in CWD = repo root)
//
// The script exits non-zero on the first failure (upload or write).
// Order is: upload first, then write the manifest. So if the upload
// fails, no half-baked manifest is visible to clients; if the write
// fails, the zip is uploaded but unreachable, which is benign — re-run
// to fix.

import { readFileSync, existsSync } from 'node:fs';
import { resolve, basename } from 'node:path';
import { parseArgs } from 'node:util';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const admin = require('firebase-admin');

const { values } = parseArgs({
  options: {
    zip:               { type: 'string' },
    'storage-path':    { type: 'string' },
    manifest:          { type: 'string' },
    'manifest-doc':    { type: 'string' },
    'service-account': { type: 'string' },
    'dry-run':         { type: 'boolean', default: false },
  },
  strict: true,
});

for (const required of ['zip', 'storage-path', 'manifest', 'manifest-doc']) {
  if (!values[required]) {
    console.error(`error: --${required} is required`);
    process.exit(2);
  }
}

const zipPath          = resolve(values.zip);
const manifestPath     = resolve(values.manifest);
const storagePath      = values['storage-path'];
const manifestDocPath  = values['manifest-doc'];

if (!existsSync(zipPath)) {
  console.error(`error: zip not found: ${zipPath}`);
  process.exit(2);
}
if (!existsSync(manifestPath)) {
  console.error(`error: manifest JSON not found: ${manifestPath}`);
  process.exit(2);
}

function resolveServiceAccountPath() {
  if (values['service-account']) return resolve(values['service-account']);
  if (process.env.GOOGLE_APPLICATION_CREDENTIALS) {
    return resolve(process.env.GOOGLE_APPLICATION_CREDENTIALS);
  }
  // Default: repo-local gitignored location.
  return resolve(process.cwd(), '.firebase/service-account.json');
}

const saPath = resolveServiceAccountPath();
if (!existsSync(saPath)) {
  // Try to read .firebaserc so the error can quote the exact project URL.
  let projectIdHint = '<project-id>';
  try {
    const rc = JSON.parse(readFileSync(resolve(process.cwd(), '.firebaserc'), 'utf8'));
    projectIdHint = rc?.projects?.default ?? projectIdHint;
  } catch {
    // .firebaserc missing or unparseable — fall back to placeholder.
  }
  console.error(
    `error: service account JSON not found at ${saPath}\n` +
    `\n` +
    `One-time setup (see scripts/firebase/README.md):\n` +
    `  1. https://console.firebase.google.com/project/${projectIdHint}/settings/serviceaccounts/adminsdk\n` +
    `  2. Click "Generate new private key".\n` +
    `  3. Save the downloaded JSON to .firebase/service-account.json (gitignored).\n` +
    `\n` +
    `Or pass an explicit path:\n` +
    `  --service-account /path/to/service-account.json\n` +
    `  GOOGLE_APPLICATION_CREDENTIALS=/path/to/service-account.json`
  );
  process.exit(2);
}

const credentials = JSON.parse(readFileSync(saPath, 'utf8'));
if (!credentials.project_id) {
  console.error(`error: ${saPath} is missing 'project_id'`);
  process.exit(2);
}

const projectId  = credentials.project_id;
// Newer Firebase projects (created 2024+) get a default bucket at
// <project>.firebasestorage.app; older projects use <project>.appspot.com.
// Allow an explicit override via env so the helper works for both.
const bucketName = process.env.FIREBASE_STORAGE_BUCKET
  ?? `${projectId}.firebasestorage.app`;
const manifestData = JSON.parse(readFileSync(manifestPath, 'utf8'));

if (values['dry-run']) {
  console.log('--- DRY RUN ---');
  console.log(`Project:          ${projectId}`);
  console.log(`Zip:              ${zipPath}`);
  console.log(`Storage:          gs://${bucketName}/${storagePath}`);
  console.log(`Manifest doc:     ${manifestDocPath}`);
  console.log(`Manifest content: ${JSON.stringify(manifestData, null, 2)}`);
  process.exit(0);
}

const app = admin.initializeApp({
  credential: admin.credential.cert(credentials),
  storageBucket: bucketName,
});

try {
  // 1. Storage upload.
  const bucket = admin.storage().bucket();
  await bucket.upload(zipPath, {
    destination: storagePath,
    metadata: { contentType: 'application/zip' },
    // gzip the upload transport, but store as-is (uncompressed file).
    gzip: false,
    resumable: false,
  });
  console.log(`✓ uploaded ${basename(zipPath)} → gs://${bucketName}/${storagePath}`);

  // 2. Firestore write.
  const db = admin.firestore();
  await db.doc(manifestDocPath).set(manifestData, { merge: false });
  console.log(`✓ wrote manifest doc ${manifestDocPath}`);
} catch (err) {
  console.error('publish failed:', err?.message ?? err);
  process.exitCode = 1;
} finally {
  await app.delete().catch(() => {});
}
