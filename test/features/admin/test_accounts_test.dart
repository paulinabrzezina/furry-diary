import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/features/admin/domain/test_accounts.dart';

// The admin panel hides the accounts of the Play pre-launch report robots.
void main() {
  test('recognises Test Lab robot accounts', () {
    expect(
        isTestLabAccount(
            'wsjvgzv3t3lgmnxnetwnjf-lvl-02@cloudtestlabaccounts.com'),
        isTrue);
    expect(isTestLabAccount(' Robot@CloudTestLabAccounts.com '), isTrue);
  });

  test('keeps real users', () {
    expect(isTestLabAccount('ala@gmail.com'), isFalse);
    expect(isTestLabAccount(''), isFalse);
    // Only the exact domain, not one that merely ends the same way.
    expect(isTestLabAccount('x@notcloudtestlabaccounts.com'), isFalse);
  });
}
