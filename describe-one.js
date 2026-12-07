// Usage:  node describe-one.js BenefitType northgate
const { execSync } = require('child_process');
const obj = process.argv[2];
const org = process.argv[3] || 'northgate';
const d = JSON.parse(execSync(`sf sobject describe --sobject ${obj} --target-org ${org} --json`,
  { encoding: 'utf8', maxBuffer: 1 << 28, stdio: ['ignore', 'pipe', 'ignore'] })).result;
for (const f of d.fields) {
  if (!f.createable) continue;
  const ref = f.referenceTo && f.referenceTo.length ? ' -> ' + f.referenceTo.join('|') : '';
  console.log(`${f.name} (${f.type})${ref}${f.nillable ? '' : ' REQUIRED'}`);
}
