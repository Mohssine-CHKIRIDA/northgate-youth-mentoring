// Run from the project folder:  node describe-required.js northgate
// Writes required-fields.txt: fields you must set to create a record.
const { execSync } = require('child_process');
const fs = require('fs');
const org = process.argv[2] || 'northgate';
const objs = ['Benefit', 'BenefitType', 'UnitOfMeasure', 'BenefitSchedule', 'BenefitSession',
  'BenefitAssignment', 'BenefitDisbursement', 'Program', 'ProgramEnrollment'];
const out = [];
for (const o of objs) {
  try {
    const d = JSON.parse(execSync(`sf sobject describe --sobject ${o} --target-org ${org} --json`,
      { encoding: 'utf8', maxBuffer: 1 << 28, stdio: ['ignore', 'pipe', 'ignore'] })).result;
    out.push(`== ${o} (required, createable) ==`);
    for (const f of d.fields) {
      if (f.createable && !f.nillable && !f.defaultedOnCreate) {
        const pl = f.type === 'picklist' ? ' [' + f.picklistValues.filter(v => v.active).map(v => v.value).join('|') + ']' : '';
        const ref = f.referenceTo && f.referenceTo.length ? ' -> ' + f.referenceTo.join('|') : '';
        out.push(`${f.name} (${f.type})${ref}${pl}`);
      }
    }
    out.push('');
  } catch (e) { out.push(`== ${o} == NOT FOUND\n`); }
}
fs.writeFileSync('required-fields.txt', out.join('\n'));
console.log('Done: required-fields.txt');