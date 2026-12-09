// Timing rules of apps_script/FamilyVaultSwitch.gs, checked against the same
// cases as test/dead_mans_switch. Run: node --test test/apps_script/switch_rules.test.js
const test = require('node:test');
const assert = require('node:assert');
const path = require('node:path');
const fs = require('node:fs');
const vm = require('node:vm');

const src = fs.readFileSync(path.join(__dirname, '../../apps_script/FamilyVaultSwitch.gs'), 'utf8');
const sandbox = { module: { exports: {} } };
vm.runInNewContext(src, sandbox);
const r = sandbox.module.exports;
// Values made in the script's context; compare them as plain JSON.
const same = (a, b) => assert.deepStrictEqual(JSON.parse(JSON.stringify(a)), b);

const H = 3600 * 1000;
const D = 24 * H;
const start = Date.parse('2026-01-01T00:00:00Z');
const policy = {
  format: 'familyvault-switch',
  enabled: true,
  checkInIntervalHours: 30 * 24,
  gracePeriodHours: 7 * 24,
  reminderLeadHours: [72, 24],
  graceReminderEveryHours: 24,
  lastCheckIn: new Date(start).toISOString(),
  packages: [
    { contactId: 'c1', email: 'a@example.com', fileId: 'f1' },
    { contactId: 'c2', email: 'b@example.com', fileId: 'f2' },
  ],
};

test('phases follow interval and grace', () => {
  assert.strictEqual(r.evaluate(policy, start, start + 10 * D).phase, 'healthy');
  assert.strictEqual(r.evaluate(policy, start, start + 27 * D).phase, 'reminderWindow');
  assert.strictEqual(r.evaluate(policy, start, start + 31 * D).phase, 'overdue');
  assert.strictEqual(r.evaluate(policy, start, start + 37 * D).phase, 'triggered');
  assert.strictEqual(r.evaluate({ ...policy, enabled: false }, start, start + 99 * D).phase, 'disabled');
});

test('minimum interval and grace of one day', () => {
  const p = { ...policy, checkInIntervalHours: 0, gracePeriodHours: 0 };
  assert.strictEqual(r.evaluate(p, start, start + 47 * H).phase, 'overdue');
  assert.strictEqual(r.evaluate(p, start, start + 48 * H).phase, 'triggered');
});

test('heartbeat newer than policy wins', () => {
  const later = start + 20 * D;
  assert.strictEqual(r.lastCheckIn(policy, { lastCheckIn: new Date(later).toISOString() }), later);
  assert.strictEqual(r.lastCheckIn(policy, null), start);
  assert.strictEqual(r.lastCheckIn({}, null), null);
});

test('schedule matches the app engine', () => {
  const s = r.scheduleForCycle(policy, start);
  const kinds = s.map((x) => x.kind);
  same(kinds.filter((k) => k === 'beforeDue').length, 2);
  same(kinds.filter((k) => k === 'duringGrace').length, 7);
  const fin = s.find((x) => x.kind === 'finalWarning');
  assert.strictEqual(fin.at, start + 36 * D);
  assert.strictEqual(fin.key, '2026-01-01T00:00:00.000Z/final');
});

test('only the latest reminder of each kind, once', () => {
  const now = start + 29.5 * D;
  const due = r.remindersToSend(policy, start, now, {});
  same(due.map((x) => x.key), ['2026-01-01T00:00:00.000Z/before/24h']);
  const sent = { [due[0].key]: now };
  assert.strictEqual(r.remindersToSend(policy, start, now, sent).length, 0);
  // During grace, "before" reminders stop.
  const g = r.remindersToSend(policy, start, start + 32 * D, {});
  same(g.map((x) => x.kind), ['duringGrace']);
});

test('release happens once per cycle and only when triggered', () => {
  assert.strictEqual(r.packagesToRelease(policy, start, start + 36 * D, {}).length, 0);
  const out = r.packagesToRelease(policy, start, start + 37 * D, {});
  same(out.map((p) => p.fileId), ['f1', 'f2']);
  const done = { [out[0].key]: 1 };
  same(r.packagesToRelease(policy, start, start + 38 * D, done).map((p) => p.fileId), ['f2']);
  assert.strictEqual(r.remindersToSend(policy, start, start + 38 * D, {}).length, 0);
});
