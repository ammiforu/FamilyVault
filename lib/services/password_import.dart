import '../models/vault_item.dart';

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
    String at(List<String> r, int i) => i >= 0 && i < r.length ? r[i].trim() : '';

    final out = <VaultItem>[];
    final now = DateTime.now().microsecondsSinceEpoch;
    for (var n = 1; n < rows.length; n++) {
      final r = rows[n];
      final password = at(r, iPass);
      final url = at(r, iUrl);
      final user = at(r, iUser);
      if (password.isEmpty && user.isEmpty) continue;
      var title = at(r, iName);
      if (title.isEmpty) title = siteName(url);
      if (title.isEmpty) title = user.isEmpty ? 'Login' : user;
      out.add(VaultItem(
        id: newId?.call(n) ?? 'pw_${now}_$n',
        title: title,
        category: VaultCategory.login,
        username: user,
        password: password,
        url: url,
        notes: at(r, iNote),
        assignedMember: assignedMember,
      ));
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
