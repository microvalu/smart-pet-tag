# scripts/firebase/ — Auto-publish helper

Tiny Node helper that `scripts/publish-firmware.sh` shells out to for
Firebase Storage uploads + Firestore manifest writes. Kept separate from
the main Flutter project so `firebase-admin` doesn't end up in the app
dependency graph.

## One-time setup

```bash
# 1. Install Node deps (once).
cd scripts/firebase && npm install
```

```bash
# 2. Generate a service account key.
#    https://console.firebase.google.com/project/<project-id>/settings/serviceaccounts/adminsdk
#    Click "Generate new private key" → downloads <project>-firebase-adminsdk-...json
```

```bash
# 3. Save it as the gitignored default location at the repo root:
mkdir -p .firebase
mv ~/Downloads/pet-tag-d9662-firebase-adminsdk-*.json .firebase/service-account.json
```

`.firebase/service-account.json` is gitignored — never commit it. If you
prefer an explicit path, set `GOOGLE_APPLICATION_CREDENTIALS=/path/to/sa.json`
in your shell rc.

## Usage

You don't normally invoke this directly. `scripts/publish-firmware.sh`
auto-detects whether the helper is set up (service account present +
`node_modules` installed) and uses it; otherwise it falls back to
printing console-upload instructions for the manual path.

Direct invocation (mostly useful for debugging the helper):

```bash
node scripts/firebase/publish.mjs \
  --zip ./build/firmware-publish/petrom-dev-3.0.0-dev-...zip \
  --storage-path firmware/dev/3.0.0-dev-.../petrom.zip \
  --manifest ./build/firmware-publish/manifest-dev.json \
  --manifest-doc firmware/dev \
  [--service-account /path/to/sa.json] \
  [--dry-run]
```

## What the helper does

1. Authenticates to Firebase using the service account JSON.
2. Uploads the DFU zip to Firebase Storage at the specified path.
3. Writes the Firestore manifest doc (full-doc replace, not merge).
4. Exits 0 on success, non-zero on failure.

If the upload succeeds but the Firestore write fails, the orphan zip is
benign — re-running the publish script overwrites it on the next try.

## Service account permissions

The default Firebase-generated service account ("Firebase Admin SDK
Service Agent") has the roles needed:
- `roles/firebaseauth.admin`
- `roles/firebase.admin` (covers Storage + Firestore writes for the project)

If you generated a narrower-scope key, ensure it has:
- `roles/storage.objectAdmin` on `<project>.appspot.com`
- `roles/datastore.user` on the Firestore database

## GitHub Actions publish (.github/workflows/publish-firmware.yml)

Same Node helper, same service account, just running in CI.

One-time secret setup:
1. Download a service account JSON (see "One-time setup" above).
2. Open the entire `.json` file in your editor; copy the full content.
3. In GitHub: **Settings → Secrets and variables → Actions → New
   repository secret**.
4. Name: `FIREBASE_SERVICE_ACCOUNT_JSON`. Value: paste the JSON content.

Optional but recommended for the prod channel:
5. **Settings → Environments → New environment → "production"** with
   "Required reviewers" set to the team members who can approve a prod
   firmware push. The workflow gates prod publishes on this
   environment, so a button-click triggers an approval request instead
   of an immediate publish.

To trigger:
1. Go to the **Actions** tab → "Publish firmware (OTA)" → **Run workflow**.
2. Pick channel + (for prod) version + notes.
3. The workflow builds firmware, runs `scripts/publish-firmware.sh`,
   and the Node helper does the Storage + Firestore writes. Done.
