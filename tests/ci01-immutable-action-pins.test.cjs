const fs = require('node:fs');
const path = require('node:path');
const root = path.join(process.cwd(), '.github', 'workflows');

function walk(dir) {
  return fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const full = path.join(dir, entry.name);
    return entry.isDirectory() ? walk(full) : /\\.(ya?ml)$/i.test(entry.name) ? [full] : [];
  });
}

const failures = [];
for (const file of walk(root)) {
  const lines = fs.readFileSync(file, 'utf8').split(/\\r?\\n/);
  lines.forEach((line, index) => {
    const match = line.match(/^\\s*uses:\\s*([^\\s#]+)/);
    if (!match) return;
    const ref = match[1];
    if (ref.startsWith('./')) return;
    if (ref.startsWith('docker://')) {
      if (!/@sha256:[a-f0-9]{64}$/i.test(ref)) failures.push(`${file}:${index + 1}: Docker action must use an immutable sha256 digest: ${ref}`);
      return;
    }
    if (!/^[A-Za-z0-9_.-]+\\/[A-Za-z0-9_.-]+@[a-f0-9]{40}$/i.test(ref)) {
      failures.push(`${file}:${index + 1}: action must use a full 40-character commit SHA: ${ref}`);
    }
  });
}

if (failures.length) {
  console.error(failures.join('\\n'));
  process.exit(1);
}
console.log('All external GitHub Actions are pinned to full commit SHAs; Docker actions use immutable digests.');
