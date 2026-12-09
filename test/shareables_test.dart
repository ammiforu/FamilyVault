import 'package:family_vault/models/insurance_policy.dart';
import 'package:family_vault/models/vehicle.dart';
import 'package:family_vault/models/warranty_receipt.dart';
import 'package:family_vault/sharing/friendly_error.dart';
import 'package:family_vault/sharing/shareables.dart';
import 'package:family_vault/sharing/sharing_crypto.dart';
import 'package:family_vault/sharing/sharing_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('vehicles can be shared', () {
    final v = Vehicle(id: 'v1', nickname: 'Family car', make: 'Toyota', model: 'Camry', year: 2026);
    final p = Shareables.fromVehicle(v);
    expect(p.type, 'vehicle');
    expect(p.title, 'Family car');
    expect(p.data['model'], 'Camry');
    expect(Shareables.typeLabel(p.type), 'Vehicle');
  });

  test('file paths on this device are never shared', () {
    final w = WarrantyReceipt(
        id: 'w1',
        itemName: 'TV',
        storeMerchant: 'Shop',
        purchaseDate: DateTime(2026),
        price: 100,
        imagePath: '/data/receipt.jpg');
    expect(Shareables.fromWarranty(w).data.containsKey('imagePath'), isFalse);

    final ins = InsurancePolicy(
        id: 'i1', provider: 'LIC', policyName: '', policyDocPath: '/data/p.pdf', claimDocPath: '/data/c.pdf');
    final p = Shareables.fromInsurance(ins);
    expect(p.title, 'LIC');
    expect(p.data.keys, isNot(contains('policyDocPath')));
    expect(p.data.keys, isNot(contains('claimDocPath')));
  });

  test('a blank name still gets a title', () {
    final v = Vehicle(id: 'v2', nickname: '  ', make: 'Kia', model: 'Soul', year: 2020);
    expect(Shareables.fromVehicle(v).title, 'Vehicle');
  });

  group('friendlyError', () {
    test('expired code', () {
      final msg = friendlyError(const AuthException('Token has expired or is invalid', statusCode: '403', code: 'otp_expired'));
      expect(msg, contains('expired'));
      expect(msg, isNot(contains('AuthApiException')));
    });

    test('missing server tables', () {
      final msg = friendlyError(const PostgrestException(message: "Could not find the table 'public.profiles'", code: 'PGRST205'));
      expect(msg, contains('server is not fully set up'));
    });

    test('wrong passphrase', () {
      expect(friendlyError(const SharingCryptoException('Wrong sharing passphrase')), contains('passphrase is not right'));
    });

    test('our own messages pass through', () {
      expect(friendlyError(const SharingException('Sign in first')), 'Sign in first');
    });

    test('anything else is plain', () {
      expect(friendlyError(StateError('boom')), 'Something went wrong. Please try again.');
    });
  });
}
