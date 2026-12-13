import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/data/models/referral_stats.dart';
import 'package:khatwa/logic/services/pending_referral_store.dart';
import 'package:khatwa/ui/widgets/code_input.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The invitation rules the app itself owns: the code formats, the field's
/// normalising, the exact share message, and the offline queue.
///
/// The server owns everything else (who may be referred, once, and for how
/// many points) and `supabase/tests/referrals.sql` is what proves that.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('code formats', () {
    test('a group code is four characters, a personal one six', () {
      expect(AppConstants.inviteCodeLength, 4);
      expect(AppConstants.referralCodeLength, 6);
    });
  });

  group('the code field', () {
    CodeTextInputFormatter formatter() =>
        CodeTextInputFormatter(length: AppConstants.referralCodeLength);

    TextEditingValue type(String text, {int? caret}) => TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
    );

    test('uppercases what a member types', () {
      final out = formatter().formatEditUpdate(
        TextEditingValue.empty,
        type('hasan5'),
      );
      expect(out.text, 'HASAN5');
    });

    test('strips spaces and symbols a paste brings along', () {
      final out = formatter().formatEditUpdate(
        TextEditingValue.empty,
        type(' ab-c 12 '),
      );
      expect(out.text, 'ABC12');
    });

    test('caps the field at the code length', () {
      final out = formatter().formatEditUpdate(
        TextEditingValue.empty,
        type('ABCDEFGHIJ'),
      );
      expect(out.text, 'ABCDEF');
    });

    test('drops Arabic-Indic digits rather than storing them', () {
      final out = formatter().formatEditUpdate(
        TextEditingValue.empty,
        type('AB٣C'),
      );
      expect(out.text, 'ABC');
    });

    test('keeps the caret where the member left it when editing inside', () {
      final out = formatter().formatEditUpdate(
        type('ABC'),
        type('AB1C', caret: 3),
      );
      expect(out.text, 'AB1C');
      expect(out.selection.baseOffset, 3);
    });
  });

  group('the invitation message', () {
    test("carries the member's own code where the reader can use it", () {
      final text = AppConstants.referralShareAr(referralCode: 'HASAN5');
      expect(text, contains('*HASAN5*'));
      expect(text, contains('تطبيق خطوة - رفيقك لقراءة القرآن'));
      expect(text, contains('انضم إليّ وابدأ رحلتك'));
      expect(text, contains(AppConstants.directDownloadUrl));
    });

    test('is never built with an empty code', () {
      // The caller waits for the code (the share button is dead until it
      // arrives), so this is the contract, not a nicety.
      expect(
        () => AppConstants.referralShareAr(referralCode: ''),
        isNot(throwsA(anything)),
      );
    });
  });

  group('the stats row', () {
    test("decodes the server's own numbers", () {
      final stats = ReferralStats.fromJson(<String, Object?>{
        'code': 'HASAN5',
        'joined': 4,
        'confirmed': 2,
        'points_each': 5,
      });
      expect(stats.code, 'HASAN5');
      expect(stats.joined, 4);
      expect(stats.confirmed, 2);
      expect(stats.pointsEach, 5);
      expect(stats.hasInvitees, isTrue);
      expect(stats.hasPendingInvitees, isTrue);
    });

    test('an empty row is an empty code, not a crash', () {
      final stats = ReferralStats.fromJson(const <String, Object?>{});
      expect(stats.hasCode, isFalse);
      expect(stats.joined, 0);
      // Nothing read yet is not "already redeemed": the gift is drawn, and the
      // server is what refuses a second code.
      expect(stats.hasRedeemed, isFalse);
    });

    test('the redeemed flag is the server\'s, and it is read as a bool', () {
      final redeemed = ReferralStats.fromJson(<String, Object?>{
        'code': 'HASAN5',
        'has_redeemed': true,
      });
      expect(redeemed.hasRedeemed, isTrue);

      // A catalogue from a server that has not been migrated yet cannot turn
      // the gift into a checkmark — and must not crash on the missing key.
      final older = ReferralStats.fromJson(<String, Object?>{'code': 'HASAN5'});
      expect(older.hasRedeemed, isFalse);
    });
  });

  group('the offline queue', () {
    test('keeps the newest code, uppercased, and clears on success', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = PendingReferralStore(await SharedPreferences.getInstance());
      expect(store.read(), isNull);

      await store.write('hasan5');
      expect(store.read(), 'HASAN5');

      await store.write('other1');
      expect(store.read(), 'OTHER1');

      await store.write(null);
      expect(store.read(), isNull);
    });
  });
}
