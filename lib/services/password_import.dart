import 'dart:convert';

import '../models/vault_item.dart';
import 'totp.dart';

/// Reads a password export from Google Password Manager / Chrome (and the
/// usual formats from Firefox, Safari, Edge, Bitwarden, 1Password and
/// LastPass) and turns each row into a login [VaultItem].
///
/// Google does not let apps read saved passwords directly, so the person
/// exports a CSV and picks it here. Everything happens on the device; the
/// rows go straight into the encrypted vault.
class PasswordImport {
  /// Where people export their Google passwords.
  static const googleExportUrl = 'https://passwords.google.com/options';

  /// Splits CSV text into rows. Handles quoted fields with commas, doubled
  /// quotes and line breaks (notes often have them), CRLF, and a BOM.
  static List<List<String>> parseCsv(String text) {
    if (text.startsWith('﻿')) text = text.substring(1);
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    var i = 0;
    void endField() {
      row.add(field.toString());
      field.clear();
    }

    void endRow() {
      endField();
      if (!(row.length == 1 && row.first.isEmpty)) rows.add(row);
      row = <String>[];
    }

    while (i < text.length) {
      final c = text[i];
      if (inQuotes) {
        if (c == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(c);
        }
      } else if (c == '"') {
        inQuotes = true;
      } else if (c == ',') {
        endField();
      } else if (c == '\r') {
        if (i + 1 < text.length && text[i + 1] == '\n') i++;
        endRow();
      } else if (c == '\n') {
        endRow();
      } else {
        field.write(c);
      }
      i++;
    }
    if (field.isNotEmpty || row.isNotEmpty) endRow();
    return rows;
  }

  static const _nameKeys = ['name', 'title', 'account'];
  static const _urlKeys = ['url', 'login_uri', 'website', 'web site', 'origin_url'];
  static const _userKeys = ['username', 'login_username', 'login', 'email', 'user'];
  static const _passKeys = ['password', 'login_password', 'pass'];
  static const _noteKeys = ['note', 'notes', 'extra', 'comments'];
  static const _totpKeys = ['totp', 'login_totp', 'otpauth', 'otp', 'one-time password', 'otp auth'];
  static const _typeKeys = ['type', 'category'];
  static const _folderKeys = ['folder', 'grouping', 'vault', 'tags'];

  /// Which app a file came from, judged by its first line, for the screen to
  /// say "Bitwarden file, 142 logins". Null when it is a plain list.
  static String? detect(String text) {
    var t = text.startsWith('﻿') ? text.substring(1) : text;
    t = t.trimLeft();
    if (t.startsWith('{')) {
      try {
        final j = json.decode(t);
        if (j is Map && (j.containsKey('items') || j.containsKey('encrypted'))) return 'Bitwarden';
      } catch (_) {}
      return null;
    }
    final first = t.split(RegExp(r'\r?\n')).first.toLowerCase();
    if (first.contains('login_uri') || first.contains('login_username')) return 'Bitwarden';
    if (first.startsWith('url,username,password') && (first.contains('grouping') || first.contains('extra'))) return 'LastPass';
    if (first.contains('otpauth') || (first.contains('title') && first.contains('website')) || (first.contains('title') && first.contains('url') && first.contains('archived'))) return '1Password';
    if (first.contains('httprealm') || first.contains('timelastused')) return 'Firefox';
    if (first.startsWith('name,url,username,password')) return 'Chrome or Google';
    return null;
  }

  static int _find(List<String> header, List<String> keys) {
    for (final k in keys) {
      final i = header.indexOf(k);
      if (i >= 0) return i;
    }
    return -1;
  }

  /// Parses an export into login items. Throws [FormatException] when the
  /// file has no password column, so the screen can say what went wrong.
  static List<VaultItem> parse(String csv, {String Function(int index)? newId, String assignedMember = 'Entire Family'}) {
    if (csv.trimLeft().replaceFirst('﻿', '').startsWith('{')) return _parseBitwardenJson(csv, newId, assignedMember);
    final rows = parseCsv(csv);
    if (rows.isEmpty) throw const FormatException('The file is empty.');
    final header = rows.first.map((h) => h.trim().toLowerCase()).toList();
    final iPass = _find(header, _passKeys);
    if (iPass < 0) {
      throw const FormatException('This doesn’t look like a password export. Pick the .csv file you exported from Google Password Manager.');
    }
    final iName = _find(header, _nameKeys);
    final iUrl = _find(header, _urlKeys);
    final iUser = _find(header, _userKeys);
    final iNote = _find(header, _noteKeys);
    final iTotp = _find(header, _totpKeys);
    final iType = _find(header, _typeKeys);
    final iFolder = _find(header, _folderKeys);
    String at(List<String> r, int i) => i >= 0 && i < r.length ? r[i].trim() : '';

    final out = <VaultItem>[];
    final now = DateTime.now().microsecondsSinceEpoch;
    for (var n = 1; n < rows.length; n++) {
      final r = rows[n];
      final password = at(r, iPass);
      var url = at(r, iUrl);
      final user = at(r, iUser);
      final kind = at(r, iType).toLowerCase();
      // LastPass keeps secure notes as rows whose address is http://sn.
      final isNote = url == 'http://sn' || kind.contains('note');
      final isCard = kind.contains('card') || kind.contains('credit');
      if (!isNote && !isCard && password.isEmpty && user.isEmpty) continue;
      if (isNote) url = '';
      var title = at(r, iName);
      if (title.isEmpty) title = siteName(url);
      if (title.isEmpty) title = user.isEmpty ? (isNote ? 'Note' : 'Login') : user;
      var notes = at(r, iNote);
      final folder = at(r, iFolder);
      if (folder.isNotEmpty) notes = notes.isEmpty ? 'Folder: $folder' : '$notes\nFolder: $folder';
      final totp = _validTotp(at(r, iTotp));
      out.add(VaultItem(
        id: newId?.call(n) ?? 'pw_${now}_$n',
        title: title,
        category: isNote ? VaultCategory.note : (isCard ? VaultCategory.card : VaultCategory.login),
        username: user,
        password: password,
        totpSecret: totp,
        url: url,
        notes: notes,
        assignedMember: assignedMember,
      ));
    }
    return out;
  }

  /// Keeps a 2-step key only if the app can make codes from it.
  static String _validTotp(String v) => v.isNotEmpty && Totp.parse(v) != null ? v : '';

  /// Bitwarden's unencrypted .json export: logins, secure notes and cards.
  /// An encrypted export cannot be read without Bitwarden itself.
  static List<VaultItem> _parseBitwardenJson(String text, String Function(int index)? newId, String member) {
    final Object? root;
    try {
      root = json.decode(text.trim().replaceFirst('﻿', ''));
    } catch (_) {
      throw const FormatException('That file is not a valid Bitwarden export.');
    }
    if (root is! Map) throw const FormatException('That file is not a valid Bitwarden export.');
    if (root['encrypted'] == true) {
      throw const FormatException('This Bitwarden export is encrypted. Export again and choose “.json” (not “.json (Encrypted)”), or use .csv.');
    }
    final items = root['items'];
    if (items is! List) throw const FormatException('No items found in the Bitwarden file.');
    final folders = <String, String>{
      for (final f in (root['folders'] as List? ?? const []))
        if (f is Map) '${f['id']}': '${f['name']}',
    };
    final out = <VaultItem>[];
    final now = DateTime.now().microsecondsSinceEpoch;
    var n = 0;
    for (final raw in items) {
      n++;
      if (raw is! Map) continue;
      final type = raw['type'];
      final name = '${raw['name'] ?? ''}'.trim();
      var notes = '${raw['notes'] ?? ''}'.trim();
      final folder = folders['${raw['folderId']}'] ?? '';
      void addFolder() {
        if (folder.isNotEmpty) notes = notes.isEmpty ? 'Folder: $folder' : '$notes\nFolder: $folder';
      }

      if (type == 1 && raw['login'] is Map) {
        final lg = raw['login'] as Map;
        final uris = (lg['uris'] as List? ?? const []).whereType<Map>().map((u) => '${u['uri'] ?? ''}').where((u) => u.isNotEmpty).toList();
        final user = '${lg['username'] ?? ''}'.trim();
        final pass = '${lg['password'] ?? ''}';
        if (pass.isEmpty && user.isEmpty && name.isEmpty) continue;
        if (uris.length > 1) notes = notes.isEmpty ? 'Other addresses: ${uris.skip(1).join(', ')}' : '$notes\nOther addresses: ${uris.skip(1).join(', ')}';
        addFolder();
        final url = uris.isEmpty ? '' : uris.first;
        out.add(VaultItem(
          id: newId?.call(n) ?? 'pw_${now}_$n',
          title: name.isNotEmpty ? name : (siteName(url).isNotEmpty ? siteName(url) : (user.isEmpty ? 'Login' : user)),
          category: VaultCategory.login,
          username: user,
          password: pass,
          totpSecret: _validTotp('${lg['totp'] ?? ''}'),
          url: url,
          notes: notes,
          assignedMember: member,
        ));
      } else if (type == 2) {
        addFolder();
        out.add(VaultItem(id: newId?.call(n) ?? 'pw_${now}_$n', title: name.isEmpty ? 'Note' : name, category: VaultCategory.note, notes: notes, assignedMember: member));
      } else if (type == 3 && raw['card'] is Map) {
        final c = raw['card'] as Map;
        final extra = [
          if ('${c['cardholderName'] ?? ''}'.isNotEmpty) 'Name: ${c['cardholderName']}',
          if ('${c['brand'] ?? ''}'.isNotEmpty) 'Brand: ${c['brand']}',
          if ('${c['expMonth'] ?? ''}'.isNotEmpty) 'Expires: ${c['expMonth']}/${c['expYear'] ?? ''}',
          if ('${c['code'] ?? ''}'.isNotEmpty) 'Security code: ${c['code']}',
        ].join('\n');
        notes = [notes, extra].where((x) => x.isNotEmpty).join('\n');
        addFolder();
        out.add(VaultItem(id: newId?.call(n) ?? 'pw_${now}_$n', title: name.isEmpty ? 'Card' : name, category: VaultCategory.card, password: '${c['number'] ?? ''}', notes: notes, assignedMember: member));
      }
      // Identities (type 4) are skipped: they hold personal details that
      // belong in the family records, not in the logins list.
    }
    return out;
  }

  /// "https://accounts.google.com/signin" -> "accounts.google.com";
  /// "android://xyz@com.netflix.mediaclient/" -> "com.netflix.mediaclient".
  static String siteName(String url) {
    var u = url.trim();
    if (u.isEmpty) return '';
    final at = u.indexOf('@');
    if (u.startsWith('android://') && at > 0) u = u.substring(at + 1);
    u = u.replaceFirst(RegExp(r'^[a-z][a-z0-9+.-]*://', caseSensitive: false), '');
    u = u.split(RegExp(r'[/?#]')).first;
    u = u.split(':').first;
    if (u.startsWith('www.')) u = u.substring(4);
    return u.toLowerCase();
  }

  static String _key(VaultItem i) => '${siteName(i.url).isEmpty ? i.title.toLowerCase() : siteName(i.url)}|${i.username.toLowerCase()}';

  /// Splits [incoming] into new logins, logins whose password changed, and
  /// exact duplicates of what the vault already has.
  static ImportPlan plan(List<VaultItem> incoming, List<VaultItem> existing) {
    final byKey = <String, VaultItem>{
      for (final e in existing.where((e) => e.category == VaultCategory.login)) _key(e): e,
    };
    final fresh = <VaultItem>[];
    final changed = <(VaultItem existing, VaultItem incoming)>[];
    var same = 0;
    final seen = <String>{};
    for (final i in incoming) {
      final k = _key(i);
      if (!seen.add(k)) {
        same++;
        continue;
      }
      final e = byKey[k];
      if (e == null) {
        fresh.add(i);
      } else if (e.password != i.password) {
        changed.add((e, i));
      } else {
        same++;
      }
    }
    return ImportPlan(fresh, changed, same);
  }
}

class ImportPlan {
  final List<VaultItem> fresh;
  final List<(VaultItem existing, VaultItem incoming)> changed;
  final int duplicates;
  const ImportPlan(this.fresh, this.changed, this.duplicates);

  int get total => fresh.length + changed.length;
}
