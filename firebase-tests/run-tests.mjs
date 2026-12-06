import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

// The standalone Firebase CLI prepends its bundled `node` to PATH. Use npm's
// actual Node executable for the test runner so --test isn't treated as a file.
const quote = value => "'" + value.replaceAll("'", "'\\''") + "'";
const command = `${quote(process.execPath)} --test --test-concurrency=1 accounts.test.mjs rules.test.mjs cooperation.test.mjs nook.test.mjs`;
const result = spawnSync('firebase', [
  'emulators:exec', '--only', 'firestore', '--project', 'demo-offlimits-rulestest',
  '--config', '../firebase.test.json', command,
], { cwd: fileURLToPath(new URL('.', import.meta.url)), stdio: 'inherit' });
if (result.error) console.error(result.error.message);
process.exit(result.status ?? 1);
