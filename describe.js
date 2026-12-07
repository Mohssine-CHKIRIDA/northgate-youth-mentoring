// Run from the project folder:  node describe.js northgate
// Writes describe-output.txt (field names only, no record data).
const { execSync } = require('child_process');
const fs = require('fs');
const org = process.argv[2] || 'northgate';
const run = (cmd) => JSON.parse(execSync(cmd, { encoding: 'utf8', maxBuffer: 1 << 28, stdio: ['ignore', 'pipe', 'ignore'] }));
let out = [];

// 1. Which relevant objects exist?
let names = [];
try {
  names = run(`sf sobject list --sobject all --target-org ${org} --json`).result;
} catch (e) { out.push('Could not list objects: ' + e.message); }
const hits = names.filter(n => /Party|Benefit|Program|Relationship|Mentor|Mentoring/i.test(n) && !/History|Share|Feed|ChangeEvent/i.test(n));
out.push('RELEVANT OBJECTS:\n' + hits.join('\n') + '\n');

// 2. Describe the ones we need
const wanted = ['ProgramEnrollment', 'Program', 'Benefit', 'BenefitSchedule', 'BenefitSession',
  'BenefitDisbursement', 'BenefitAssignment', 'AccountContactRelation', 'PartyRelationshipGroup'];
const extra = hits.filter(n => /PartyRelationshipGroup/i.test(n) && !wanted.includes(n));
for (const obj of [...wanted, ...extra]) {
  try {
    const d = run(`sf sobject describe --sobject ${obj} --target-org ${org} --json`).result;
    out.push(`== ${obj} ==`);
    for (const f of d.fields) {
      const ref = f.referenceTo && f.referenceTo.length ? ' -> ' + f.referenceTo.join('|') : '';
      out.push(`${f.name} (${f.type})${ref}`);
    }
    out.push('');
  } catch (e) { out.push(`== ${obj} == NOT FOUND\n`); }
}

// 3. Person account bits on Account
try {
  const d = run(`sf sobject describe --sobject Account --target-org ${org} --json`).result;
  out.push('== Account (Person*, custom, and Is* fields only) ==');
  for (const f of d.fields) if (/^Person|__c$|^IsPersonAccount/.test(f.name)) out.push(`${f.name} (${f.type})`);
} catch (e) { out.push('Account describe failed'); }

fs.writeFileSync('describe-output.txt', out.join('\n'));
console.log('Done: describe-output.txt (' + out.length + ' lines)');