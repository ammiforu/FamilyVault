import 'package:family_vault/models/vault_item.dart';
import 'package:family_vault/services/password_import.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads a Google Password Manager export, including quoted notes', () {
    const csv = '﻿name,url,username,password,note\r\n'
        'accounts.google.com,https://accounts.google.com/signin,me@x.com,"pa,ss""1",\r\n'
        'Netflix,android://abc@com.netflix.mediaclient/,fam@x.com,n3tflix,"line one\nline two"\r\n'
        ',https://www.chase.com/login,dad,ch4se,\r\n'
        ',,,,\r\n';
    final items = PasswordImport.parse(csv);
    expect(items, hasLength(3));
    expect(items[0].password, 'pa,ss"1');
    expect(items[0].category, VaultCategory.login);
    expect(items[1].notes, 'line one\nline two');
    expect(items[2].title, 'chase.com');
    expect(items.map((i) => i.id).toSet(), hasLength(3));
  });

  test('reads Firefox and Bitwarden headers', () {
    final ff = PasswordImport.parse('"url","username","password","httpRealm"\n"https://a.com","u","p",""\n');
    expect(ff.single.title, 'a.com');
    final bw = PasswordImport.parse('folder,favorite,type,name,notes,fields,reminder_prompt,login_uri,login_username,login_password,login_totp\n'
        ',,login,Bank,,,,https://bank.com,me,secret,\n');
    expect(bw.single.title, 'Bank');
    expect(bw.single.password, 'secret');
    expect(bw.single.username, 'me');
  });

  test('a file without a password column is refused with a clear message', () {
    expect(() => PasswordImport.parse('a,b\n1,2\n'), throwsA(isA<FormatException>()));
  });

  test('site names from urls', () {
    expect(PasswordImport.siteName('https://www.amazon.com/ap/signin?x=1'), 'amazon.com');
    expect(PasswordImport.siteName('android://hash@com.whatsapp/'), 'com.whatsapp');
    expect(PasswordImport.siteName('http://192.168.1.1:8080/'), '192.168.1.1');
  });

  test('plan separates new, changed and duplicate logins', () {
    final existing = [
      VaultItem(id: 'e1', title: 'Chase', category: VaultCategory.login, username: 'Dad', password: 'old', url: 'https://chase.com'),
      VaultItem(id: 'e2', title: 'Netflix', category: VaultCategory.login, username: 'fam', password: 'same', url: 'https://netflix.com'),
    ];
    final incoming = PasswordImport.parse('name,url,username,password\n'
        'chase,https://www.chase.com/x,dad,new\n'
        'netflix,https://netflix.com,fam,same\n'
        'netflix,https://netflix.com,fam,same\n'
        'gmail,https://mail.google.com,me,pw\n');
    final plan = PasswordImport.plan(incoming, existing);
    expect(plan.fresh.single.title, 'gmail');
    expect(plan.changed.single.$1.id, 'e1');
    expect(plan.changed.single.$2.password, 'new');
    expect(plan.duplicates, 2);
  });
}
