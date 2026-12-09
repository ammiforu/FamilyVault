/**
 * FamilyVault dead man's switch timer.
 *
 * Runs inside YOUR OWN Google account, so nobody else runs a server for it.
 * The FamilyVault app keeps two small files in your Drive folder
 * FamilyVault/switch:
 *   familyvault-switch.json  how often you check in, the grace period, and
 *                            which sealed package goes to which email
 *   heartbeat.json           the time of your last check-in
 * Neither file holds any vault contents. The packages in
 * FamilyVault/switch/release are encrypted for each person on your phone.
 *
 * Every hour this script:
 *   - emails you a reminder before a check-in is due and during the grace
 *     period (from your own Gmail, to yourself);
 *   - when the grace period is over, shares each person's package with them
 *     and emails them how to open it in FamilyVault. It does this once.
 *
 * Setup (once): paste this file into a new project at script.google.com,
 * choose the function "install" and press Run, then allow access.
 * To stop it: run "uninstall", or delete the project.
 */

var POLICY_FILE = 'familyvault-switch.json';
var HEARTBEAT_FILE = 'heartbeat.json';
var HOUR = 3600 * 1000;
var MIN_INTERVAL_HOURS = 24; // same floor as the app
var MIN_GRACE_HOURS = 24;

// ---------------------------------------------------------------------------
// Setup

function install() {
  uninstall();
  ScriptApp.newTrigger('checkSwitch').timeBased().everyHours(1).create();
  checkSwitch();
  Logger.log('FamilyVault switch timer is on. It checks every hour.');
}

function uninstall() {
  ScriptApp.getProjectTriggers().forEach(function (t) {
    if (t.getHandlerFunction() === 'checkSwitch') ScriptApp.deleteTrigger(t);
  });
}

// ---------------------------------------------------------------------------
// Timing rules. Pure functions, kept in step with
// lib/dead_mans_switch/switch_engine.dart (tested in test/apps_script).

function parseTime(v) {
  if (!v) return null;
  var t = Date.parse(v);
  return isNaN(t) ? null : t;
}

/** Last check-in: the later of the policy file and the heartbeat file. */
function lastCheckIn(policy, heartbeat) {
  var a = parseTime(policy && policy.lastCheckIn);
  var b = parseTime(heartbeat && heartbeat.lastCheckIn);
  if (a === null) return b;
  if (b === null) return a;
  return Math.max(a, b);
}

/** {phase, due, releaseAt}; phase is disabled|healthy|reminderWindow|overdue|triggered. */
function evaluate(policy, last, now) {
  if (!policy || policy.enabled !== true || last === null) return { phase: 'disabled' };
  var interval = Math.max(policy.checkInIntervalHours || 0, MIN_INTERVAL_HOURS) * HOUR;
  var grace = Math.max(policy.gracePeriodHours || 0, MIN_GRACE_HOURS) * HOUR;
  var due = last + interval;
  var releaseAt = due + grace;
  var leads = (policy.reminderLeadHours || []).map(function (h) { return h * HOUR; });
  var maxLead = leads.length ? Math.max.apply(null, leads) : 0;
  var phase;
  if (now >= releaseAt) phase = 'triggered';
  else if (now >= due) phase = 'overdue';
  else if (maxLead > 0 && now >= due - maxLead) phase = 'reminderWindow';
  else phase = 'healthy';
  return { phase: phase, due: due, releaseAt: releaseAt };
}

/** Every reminder in this check-in cycle, oldest first: {key, kind, at}. */
function scheduleForCycle(policy, last) {
  var s = evaluate(policy, last, last);
  if (s.phase === 'disabled') return [];
  var cycle = new Date(last).toISOString();
  var interval = s.due - last;
  var out = [];
  (policy.reminderLeadHours || []).forEach(function (h) {
    var lead = h * HOUR;
    if (lead <= 0 || lead >= interval) return;
    out.push({ key: cycle + '/before/' + h + 'h', kind: 'beforeDue', at: s.due - lead });
  });
  var every = (policy.graceReminderEveryHours || 0) * HOUR;
  if (every > 0) {
    for (var t = s.due, i = 0; t < s.releaseAt; t += every, i++) {
      out.push({ key: cycle + '/grace/' + i, kind: 'duringGrace', at: t });
    }
  }
  var finalAt = s.releaseAt - 24 * HOUR;
  out.push({ key: cycle + '/final', kind: 'finalWarning', at: finalAt < s.due ? s.due : finalAt });
  out.sort(function (a, b) { return a.at - b.at; });
  return out;
}

/** Reminders due now and not yet sent; only the latest of each kind. */
function remindersToSend(policy, last, now, sent) {
  var s = evaluate(policy, last, now);
  if (s.phase === 'disabled' || s.phase === 'triggered') return [];
  var latest = {};
  scheduleForCycle(policy, last).forEach(function (r) {
    if (r.at > now) return;
    if (s.phase === 'overdue' && r.kind === 'beforeDue') return;
    latest[r.kind] = r;
  });
  return Object.keys(latest)
    .map(function (k) { return latest[k]; })
    .filter(function (r) { return !sent[r.key]; })
    .sort(function (a, b) { return a.at - b.at; });
}

/** Packages to release now: triggered, and not released for this cycle yet. */
function packagesToRelease(policy, last, now, released) {
  var s = evaluate(policy, last, now);
  if (s.phase !== 'triggered') return [];
  var cycle = new Date(last).toISOString();
  return (policy.packages || []).filter(function (p) {
    return p && p.fileId && p.email && !released[cycle + '/' + p.contactId];
  }).map(function (p) {
    return { key: cycle + '/' + p.contactId, contactId: p.contactId, email: p.email, fileId: p.fileId };
  });
}

// ---------------------------------------------------------------------------
// Google services (not used by the tests)

function readJson(name) {
  var files = DriveApp.getFilesByName(name);
  var newest = null;
  while (files.hasNext()) {
    var f = files.next();
    if (f.isTrashed()) continue;
    if (!newest || f.getLastUpdated() > newest.getLastUpdated()) newest = f;
  }
  if (!newest) return null;
  try {
    return JSON.parse(newest.getBlob().getDataAsString());
  } catch (e) {
    return null;
  }
}

function loadState(key) {
  var raw = PropertiesService.getScriptProperties().getProperty(key);
  return raw ? JSON.parse(raw) : {};
}

function saveState(key, value) {
  PropertiesService.getScriptProperties().setProperty(key, JSON.stringify(value));
}

function fmt(ms) {
  return Utilities.formatDate(new Date(ms), Session.getScriptTimeZone(), 'EEE d MMM yyyy, HH:mm');
}

function checkSwitch() {
  var policy = readJson(POLICY_FILE);
  if (!policy || policy.format !== 'familyvault-switch') return;
  var last = lastCheckIn(policy, readJson(HEARTBEAT_FILE));
  var now = Date.now();
  var s = evaluate(policy, last, now);
  var me = Session.getEffectiveUser().getEmail();

  var sent = loadState('sentReminders');
  remindersToSend(policy, last, now, sent).forEach(function (r) {
    var subject, body;
    if (r.kind === 'beforeDue') {
      subject = 'FamilyVault: please check in by ' + fmt(s.due);
      body = 'Open FamilyVault and tap "I\'m OK" before ' + fmt(s.due) + '.';
    } else {
      subject = (r.kind === 'finalWarning' ? 'FINAL WARNING. ' : '') +
        'FamilyVault will release your records on ' + fmt(s.releaseAt);
      body = 'You missed a check-in. If you do nothing, the people you chose will receive their records on ' +
        fmt(s.releaseAt) + '. Open FamilyVault and tap "I\'m OK" to stop this.';
    }
    MailApp.sendEmail(me, subject, body + '\n\nThis email was sent by your own FamilyVault switch script.');
    sent[r.key] = now;
  });
  saveState('sentReminders', sent);

  var released = loadState('released');
  var owner = policy.ownerName || me;
  packagesToRelease(policy, last, now, released).forEach(function (p) {
    var file;
    try {
      file = DriveApp.getFileById(p.fileId);
    } catch (e) {
      Logger.log('Package for ' + p.email + ' is missing: ' + e);
      return;
    }
    var link;
    try {
      file.addViewer(p.email); // works when the address is a Google account
      link = file.getUrl();
    } catch (e) {
      // Not a Google account: anyone with the link can download the
      // encrypted file, which only that person's FamilyVault can open.
      file.setSharing(DriveApp.Access.ANYONE_WITH_LINK, DriveApp.Permission.VIEW);
      link = file.getUrl();
    }
    MailApp.sendEmail(p.email, owner + ' left you records in FamilyVault',
      owner + ' set up FamilyVault to send you some records if they stopped checking in. ' +
      'They have not checked in since ' + fmt(last) + '.\n\n' +
      '1. Download this file: ' + link + '\n' +
      '2. Open FamilyVault, go to More > Dead Man\'s Switch, tap "Someone left you records? Open them here", and choose the file.\n\n' +
      'The file is encrypted so only your FamilyVault can open it.');
    released[p.key] = now;
  });
  saveState('released', released);

  if (s.phase === 'triggered') {
    var notice = 'familyvault-switch-released.json';
    if (!readJson(notice)) {
      var folder = DriveApp.getFileById(findFileId(POLICY_FILE)).getParents().next();
      folder.createFile(notice, JSON.stringify({ releasedAt: new Date(now).toISOString() }), 'application/json');
    }
  }
}

function findFileId(name) {
  var files = DriveApp.getFilesByName(name);
  return files.hasNext() ? files.next().getId() : null;
}

if (typeof module !== 'undefined') {
  module.exports = { lastCheckIn: lastCheckIn, evaluate: evaluate, scheduleForCycle: scheduleForCycle,
    remindersToSend: remindersToSend, packagesToRelease: packagesToRelease };
}
