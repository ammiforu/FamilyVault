/// The "if something happens" guide: questions a family needs answered, a
/// readiness check against what is already in the vault, and fill-in drafts
/// (letters, will and power of attorney outlines). All on the device.
library;

class GuideQuestion {
  final String id;
  final String section;
  final String label;
  final String hint;
  const GuideQuestion(this.id, this.section, this.label, this.hint);
}

class LegacyGuide {
  LegacyGuide._();

  static const sections = ['People to call', 'Where things are', 'Money and bills', 'Your wishes', 'Online life'];

  static const questions = <GuideQuestion>[
    GuideQuestion('executor', 'People to call', 'Who is your executor or the person in charge?', 'Name, phone, relationship'),
    GuideQuestion('lawyer', 'People to call', 'Lawyer', 'Name, firm, phone'),
    GuideQuestion('advisor', 'People to call', 'Accountant or financial adviser', 'Name, phone'),
    GuideQuestion('employer', 'People to call', 'Employer or business partner to tell', 'Name, phone'),
    GuideQuestion('firstcall', 'People to call', 'Who should be told first?', 'Names and numbers, in order'),
    GuideQuestion('will_where', 'Where things are', 'Where is the signed will?', 'Lawyer\'s office, home safe, bank box…'),
    GuideQuestion('safe_where', 'Where things are', 'Safe or safe deposit box', 'Where it is, where the key or code is'),
    GuideQuestion('docs_where', 'Where things are', 'Passports, birth and marriage certificates, deeds', 'Which folder or drawer'),
    GuideQuestion('devices', 'Where things are', 'How to open your phone and computer', 'Not the passwords themselves. Say where they are kept.'),
    GuideQuestion('vault_access', 'Where things are', 'How family can open FamilyVault', 'Who knows the passphrase, or the dead man\'s switch set up'),
    GuideQuestion('insurance_where', 'Money and bills', 'Life and other insurance', 'Companies and where the policies are'),
    GuideQuestion('accounts_note', 'Money and bills', 'Bank and investment accounts, in short', 'Banks, rough purpose, who else is on them'),
    GuideQuestion('bills_who', 'Money and bills', 'Who pays the bills now, and what must not lapse?', 'Mortgage, insurance, utilities, school fees'),
    GuideQuestion('debts', 'Money and bills', 'Loans and money owed to you', 'Who, how much, any papers'),
    GuideQuestion('funeral', 'Your wishes', 'Funeral or memorial', 'Burial or cremation, place, music, who speaks, anything prepaid'),
    GuideQuestion('care', 'Your wishes', 'Care of children, dependants or parents', 'Who, and what they should know'),
    GuideQuestion('pets', 'Your wishes', 'Pets', 'Who takes them, vet details'),
    GuideQuestion('keepsakes', 'Your wishes', 'Keepsakes and who should have them', 'Item and person'),
    GuideQuestion('medical', 'Your wishes', 'Medical wishes and organ donation', 'Where your living will or directive is'),
    GuideQuestion('email_wish', 'Online life', 'Email and social media accounts', 'Close, memorialise, or hand over'),
    GuideQuestion('subs', 'Online life', 'Subscriptions and memberships to cancel', 'Streaming, gym, software, domains'),
    GuideQuestion('photos', 'Online life', 'Photos, files and cloud storage', 'Where they are and who should get copies'),
  ];

  static GuideQuestion? byId(String id) {
    for (final q in questions) {
      if (q.id == id) return q;
    }
    return null;
  }

  static int answered(Map<String, String> answers) =>
      questions.where((q) => (answers[q.id] ?? '').trim().isNotEmpty).length;
}

/// What the vault already holds that a family would need.
class ReadinessFacts {
  final bool hasWill; // a document in "Wills & legal"
  final bool hasId; // passports and IDs
  final bool hasInsurance;
  final bool hasEmergencyCard;
  final bool hasAccounts;
  final bool switchArmed;
  final bool hasTrustedPeople;
  final bool hasHealth;
  const ReadinessFacts({
    this.hasWill = false,
    this.hasId = false,
    this.hasInsurance = false,
    this.hasEmergencyCard = false,
    this.hasAccounts = false,
    this.switchArmed = false,
    this.hasTrustedPeople = false,
    this.hasHealth = false,
  });
}

class ReadinessCheck {
  final String title;
  final String detail;
  final bool done;
  const ReadinessCheck(this.title, this.detail, this.done);
}

class Readiness {
  Readiness._();

  static List<ReadinessCheck> checks(ReadinessFacts f, Map<String, String> answers) {
    bool has(String id) => (answers[id] ?? '').trim().isNotEmpty;
    return [
      ReadinessCheck('A will is saved', 'Add a scan of the signed will under Wills & legal.', f.hasWill),
      ReadinessCheck('Say where the signed original is', 'Copies are not always accepted.', has('will_where')),
      ReadinessCheck('IDs and passports are saved', 'Needed for almost every claim.', f.hasId),
      ReadinessCheck('Insurance policies are saved', 'Life, health, home and vehicle.', f.hasInsurance),
      ReadinessCheck('Accounts are listed', 'So nothing is found years late.', f.hasAccounts),
      ReadinessCheck('An emergency card exists', 'Who to call, allergies, medicines.', f.hasEmergencyCard),
      ReadinessCheck('Someone is named to be told first', 'People to call, in the guide.', has('firstcall') || has('executor')),
      ReadinessCheck('Someone can open this vault', 'Turn on the dead man\'s switch or share the passphrase safely.', f.switchArmed && f.hasTrustedPeople),
      ReadinessCheck('Funeral wishes are written down', 'It spares the family guessing.', has('funeral')),
    ];
  }

  static int percent(List<ReadinessCheck> c) => c.isEmpty ? 0 : (100 * c.where((x) => x.done).length / c.length).round();
}

class TemplateField {
  final String key;
  final String label;
  final String hint;
  final bool multiline;

  /// A guide answer or vault value to start from.
  final String? prefillFrom;
  const TemplateField(this.key, this.label, {this.hint = '', this.multiline = false, this.prefillFrom});
}

class LegacyTemplate {
  final String id;
  final String title;
  final String summary;
  final bool isLegal;
  final List<TemplateField> fields;
  final String body;
  const LegacyTemplate(this.id, this.title, this.summary, this.fields, this.body, {this.isLegal = false});

  /// Replaces {{key}} with the value; a blank value becomes a visible gap so
  /// nobody mistakes an unfinished draft for a finished one.
  String render(Map<String, String> values) => body.replaceAllMapped(RegExp(r'\{\{(\w+)\}\}'), (m) {
        final v = (values[m.group(1)] ?? '').trim();
        return v.isEmpty ? '[__________]' : v;
      });

  /// Fields still blank.
  List<TemplateField> missing(Map<String, String> values) => [for (final f in fields) if ((values[f.key] ?? '').trim().isEmpty) f];
}

class LegacyTemplates {
  LegacyTemplates._();

  static const legalNotice = 'DRAFT FOR DISCUSSION. This is not legal advice and is not a valid will or power of attorney until it is '
      'checked by a lawyer and signed, witnessed and (where required) notarised under the law where you live. Rules differ by country and state.';

  static const all = <LegacyTemplate>[
    LegacyTemplate(
      'letter_family',
      'Letter to my family',
      'Words only you can write, kept with the vault.',
      [
        TemplateField('to', 'To', hint: 'Names'),
        TemplateField('from', 'From', hint: 'Your name'),
        TemplateField('message', 'What I want you to know', multiline: true),
        TemplateField('thanks', 'What I am grateful for', multiline: true),
        TemplateField('wish', 'What I hope for you', multiline: true),
      ],
      'To {{to}},\n\nIf you are reading this, I am not there to say it myself.\n\n{{message}}\n\nThank you for {{thanks}}\n\nMy hope for you: {{wish}}\n\nWith all my love,\n{{from}}\n',
    ),
    LegacyTemplate(
      'executor_note',
      'Note to my executor',
      'First steps, in order, so nobody has to guess.',
      [
        TemplateField('name', 'Your name'),
        TemplateField('executor', 'Executor', prefillFrom: 'executor'),
        TemplateField('will_where', 'Where the signed will is', prefillFrom: 'will_where'),
        TemplateField('lawyer', 'Lawyer', prefillFrom: 'lawyer'),
        TemplateField('vault_access', 'How to open the FamilyVault', prefillFrom: 'vault_access', multiline: true),
        TemplateField('first', 'First calls', prefillFrom: 'firstcall', multiline: true),
        TemplateField('bills', 'Bills that must not lapse', prefillFrom: 'bills_who', multiline: true),
      ],
      'Note to {{executor}} from {{name}}\n\n1. Find the signed will: {{will_where}}\n2. Call my lawyer: {{lawyer}}\n3. Ask for several copies of the death certificate. Banks, insurers and the government each want one.\n4. Open my FamilyVault: {{vault_access}}\n   It lists my accounts, policies, documents and contacts.\n5. Tell these people first: {{first}}\n6. Keep these paid while things are sorted out: {{bills}}\n7. Do not close accounts or sell anything until you have talked to the lawyer.\n\nThank you for doing this for me.\n{{name}}\n',
    ),
    LegacyTemplate(
      'funeral',
      'Funeral and memorial wishes',
      'So the family is not left guessing at a hard time.',
      [
        TemplateField('name', 'Your name'),
        TemplateField('wishes', 'My wishes', prefillFrom: 'funeral', multiline: true),
        TemplateField('prepaid', 'Anything already paid or arranged', multiline: true),
        TemplateField('music', 'Music, readings, flowers', multiline: true),
        TemplateField('notes', 'Please also', multiline: true),
      ],
      'Funeral and memorial wishes of {{name}}\n\nMy wishes: {{wishes}}\n\nAlready paid or arranged: {{prepaid}}\n\nMusic, readings, flowers: {{music}}\n\nPlease also: {{notes}}\n\nThese are wishes, not demands. Do what feels right for you.\n',
    ),
    LegacyTemplate(
      'digital',
      'Instructions for my online accounts',
      'What to do with email, social media, photos and subscriptions.',
      [
        TemplateField('name', 'Your name'),
        TemplateField('email', 'Email and social media', prefillFrom: 'email_wish', multiline: true),
        TemplateField('subs', 'Subscriptions to cancel', prefillFrom: 'subs', multiline: true),
        TemplateField('photos', 'Photos and files', prefillFrom: 'photos', multiline: true),
        TemplateField('devices', 'Phones and computers', prefillFrom: 'devices', multiline: true),
      ],
      'Digital instructions of {{name}}\n\nEmail and social media: {{email}}\n\nSubscriptions to cancel: {{subs}}\n\nPhotos and files: {{photos}}\n\nPhones and computers: {{devices}}\n\nLogins are in my FamilyVault. Please do not guess passwords: too many tries can lock an account for good.\n',
    ),
    LegacyTemplate(
      'will_outline',
      'Will: outline to take to a lawyer',
      'Gets your decisions in order. A lawyer makes it valid.',
      [
        TemplateField('name', 'Your full name'),
        TemplateField('city', 'City and country you live in'),
        TemplateField('executor', 'Executor', prefillFrom: 'executor'),
        TemplateField('backup', 'Backup executor'),
        TemplateField('guardian', 'Guardian for children (if any)', prefillFrom: 'care'),
        TemplateField('gifts', 'Specific gifts: item, person', prefillFrom: 'keepsakes', multiline: true),
        TemplateField('residue', 'Everything else goes to', multiline: true),
        TemplateField('if_first', 'If that person cannot inherit, then', multiline: true),
      ],
      '${LegacyTemplates.legalNotice}\n\nOUTLINE OF THE LAST WILL OF {{name}}, of {{city}}\n\n1. I revoke all earlier wills.\n2. I name {{executor}} as my executor. If they cannot act, I name {{backup}}.\n3. Guardian for any minor children: {{guardian}}\n4. Specific gifts: {{gifts}}\n5. All the rest of what I own goes to {{residue}}.\n6. If that person cannot inherit, it goes to {{if_first}}.\n7. Debts, taxes and funeral costs are paid from my estate before gifts.\n\nSigned: ____________________   Date: ____________\nWitness 1: ____________________\nWitness 2: ____________________\n(Witness rules differ. Ask your lawyer who may witness.)\n',
      isLegal: true,
    ),
    LegacyTemplate(
      'poa_outline',
      'Power of attorney: outline to take to a lawyer',
      'Who may act for you on money or health if you cannot.',
      [
        TemplateField('name', 'Your full name'),
        TemplateField('agent', 'Person who will act for you'),
        TemplateField('backup', 'Backup person'),
        TemplateField('scope', 'What they may do', hint: 'Pay bills, manage accounts, sell property, medical decisions…', multiline: true),
        TemplateField('limits', 'What they may NOT do', multiline: true),
        TemplateField('when', 'Starts', hint: 'Straight away, or only if I cannot decide for myself'),
      ],
      '${LegacyTemplates.legalNotice}\n\nOUTLINE OF A POWER OF ATTORNEY\n\nGiven by: {{name}}\nTo (my agent): {{agent}}   Backup: {{backup}}\n\nMy agent may: {{scope}}\nMy agent may not: {{limits}}\nThis begins: {{when}}\nIt ends when I cancel it in writing or when I die.\n\nMy agent must act in my interest, keep my money apart from theirs, and keep records.\n\nSigned: ____________________   Date: ____________\nWitness / notary: ____________________\n',
      isLegal: true,
    ),
  ];

  static LegacyTemplate? byId(String id) {
    for (final t in all) {
      if (t.id == id) return t;
    }
    return null;
  }
}
