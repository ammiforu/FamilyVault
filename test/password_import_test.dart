import 'package:family_vault/models/vault_item.dart';
import 'package:family_vault/services/password_import.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  importerTests();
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

// Importers for other password managers.
void importerTests() {
  group('other managers', () {
    test('Bitwarden csv: login with 2-step key, secure note and card', () {
      const csv = 'folder,favorite,type,name,notes,fields,reminder_prompt,login_uri,login_username,login_password,login_totp\n'
          'Work,1,login,GitHub,,,,https://github.com,dev,gh-pass,JBSWY3DPEHPK3PXP\n'
          ',,note,Wifi code,"router is behind the TV",,,,,,\n'
          ',,login,Bad key,,,,https://x.com,u,p,not-a-key\n';
      expect(PasswordImport.detect(csv), 'Bitwarden');
      final r = PasswordImport.parse(csv);
      expect(r, hasLength(3));
      expect((r[0].title, r[0].totpSecret, r[0].notes), ('GitHub', 'JBSWY3DPEHPK3PXP', 'Folder: Work'));
      expect((r[1].category, r[1].notes), (VaultCategory.note, 'router is behind the TV'));
      expect(r[2].totpSecret, '', reason: 'unusable keys are dropped, the login is kept');
    });

    test('Bitwarden json: logins, notes, cards, folders; identities skipped; encrypted refused', () {
      const j = '{"encrypted":false,"folders":[{"id":"f1","name":"Family"}],"items":['
          '{"type":1,"name":"Bank","folderId":"f1","notes":"n","login":{"username":"me","password":"pw","totp":"otpauth://totp/B?secret=JBSWY3DPEHPK3PXP","uris":[{"uri":"https://bank.com"},{"uri":"https://bank.co.uk"}]}},'
          '{"type":2,"name":"Alarm","notes":"1234 then #"},'
          '{"type":3,"name":"Visa","card":{"cardholderName":"A B","number":"4111111111111111","expMonth":"12","expYear":"2030","code":"123","brand":"Visa"}},'
          '{"type":4,"name":"Me","identity":{}}]}';
      expect(PasswordImport.detect(j), 'Bitwarden');
      final r = PasswordImport.parse(j);
      expect(r.map((i) => i.category), [VaultCategory.login, VaultCategory.note, VaultCategory.card]);
      expect(r[0].url, 'https://bank.com');
      expect(r[0].notes, contains('Other addresses: https://bank.co.uk'));
      expect(r[0].notes, contains('Folder: Family'));
      expect(r[0].totpSecret, startsWith('otpauth://'));
      expect(r[2].password, '4111111111111111');
      expect(r[2].notes, contains('Expires: 12/2030'));
      expect(() => PasswordImport.parse('{"encrypted":true,"data":"x"}'), throwsA(isA<FormatException>()));
      expect(() => PasswordImport.parse('{not json'), throwsA(isA<FormatException>()));
    });

    test('1Password csv with OTPAuth and secure notes', () {
      const csv = 'Title,Url,Username,Password,OTPAuth,Favorite,Archived,Tags,Notes\n'
          'Netflix,https://netflix.com,fam@x.com,nf-pass,otpauth://totp/N?secret=JBSWY3DPEHPK3PXP,0,0,streaming,"shared plan"\n';
      expect(PasswordImport.detect(csv), '1Password');
      final r = PasswordImport.parse(csv).single;
      expect((r.title, r.username, r.totpSecret.isNotEmpty, r.notes), ('Netflix', 'fam@x.com', true, 'shared plan\nFolder: streaming'));
    });

    test('LastPass csv: logins, secure notes (http://sn) and totp column', () {
      const csv = 'url,username,password,totp,extra,name,grouping,fav\n'
          'https://paypal.com,me,pp-pass,JBSWY3DPEHPK3PXP,,PayPal,Money,0\n'
          'http://sn,,,,"NoteType:Server\nLanguage:en-US\nNotes:rack 4",Server,,0\n';
      expect(PasswordImport.detect(csv), 'LastPass');
      final r = PasswordImport.parse(csv);
      expect(r, hasLength(2));
      expect((r[0].title, r[0].totpSecret, r[0].notes), ('PayPal', 'JBSWY3DPEHPK3PXP', 'Folder: Money'));
      expect((r[1].category, r[1].url), (VaultCategory.note, ''));
      expect(r[1].notes, contains('rack 4'));
    });

    test('plain Chrome and Firefox files still read, and are labelled', () {
      expect(PasswordImport.detect('name,url,username,password,note\n'), 'Chrome or Google');
      expect(PasswordImport.detect('"url","username","password","httpRealm"\n'), 'Firefox');
      expect(PasswordImport.detect('a,b\n'), isNull);
    });

    test('re-importing the same file adds nothing', () {
      const csv = 'url,username,password,totp,extra,name,grouping,fav\nhttps://a.com,u,p,,,A,,0\n';
      final first = PasswordImport.parse(csv);
      final plan = PasswordImport.plan(PasswordImport.parse(csv), first);
      expect((plan.fresh.length, plan.changed.length, plan.duplicates), (0, 0, 1));
    });
  });
}
