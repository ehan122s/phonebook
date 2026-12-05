import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend/pages/login/login.dart';
import 'package:frontend/services/google_auth_service.dart';
import 'package:frontend/services/material_download_service.dart';
import 'package:frontend/services/monitoring_calculator.dart';
import 'package:frontend/services/notification_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('clearAuthSessionKeys wipes sensitive & legacy multi-account cache keys', () async {
    SharedPreferences.setMockInitialValues({
      'token': 'secret_bearer_token',
      'user_id': '42',
      'email': 'akun.a@kehutanan.go.id',
      'role': 'admin',
      'last_verified_password': 'plaintext_password',
      'remember_password': 'plaintext_password',
      'profil_email_nip': '12345 • akun.a@kehutanan.go.id',
      'phonebook_bug_reports_v1': '[{"id":1}]',
      'phonebook_user_folder_archives_v1': '[{"id":2}]',
      'phonebook_laporan_drafts_v1': '[{"id":3}]',
      'phonebook_jadwal_items_v1': '[{"id":4}]',
      'phonebook_triggered_reminders_v3': ['sig1'],
      'remember_email': 'akun.a@kehutanan.go.id',
    });

    final prefs = await SharedPreferences.getInstance();
    await clearAuthSessionKeys(prefs);
    await NotificationService.instance.resetForAccountSwitch();

    expect(prefs.getString('token'), isNull);
    expect(prefs.getString('user_id'), isNull);
    expect(prefs.getString('email'), isNull);
    expect(prefs.getString('role'), isNull);
    expect(prefs.getString('last_verified_password'), isNull);
    expect(prefs.getString('remember_password'), isNull);
    expect(prefs.getString('profil_email_nip'), isNull);
    expect(prefs.getString('phonebook_bug_reports_v1'), isNull);
    expect(prefs.getString('phonebook_user_folder_archives_v1'), isNull);
    expect(prefs.getString('phonebook_laporan_drafts_v1'), isNull);
    expect(prefs.getString('phonebook_jadwal_items_v1'), isNull);
    expect(prefs.getStringList('phonebook_triggered_reminders_v3'), isNull);
    // remember_email tetap dijaga jika pengguna memilih Ingat Saya (tanpa password)
    expect(prefs.getString('remember_email'), 'akun.a@kehutanan.go.id');
  });

  test('GoogleAuthService.isAdminRole strictly relies on server role only', () {
    expect(GoogleAuthService.isAdminRole('admin'), isTrue);
    expect(GoogleAuthService.isAdminRole(' ADMIN '), isTrue);
    expect(GoogleAuthService.isAdminRole('user'), isFalse);
    expect(GoogleAuthService.isAdminRole(''), isFalse);
    expect(GoogleAuthService.isAdminRole(null), isFalse);
  });

  test('MaterialDownloadService fails honestly on unreachable server material instead of faking PDF', () async {
    final result = await MaterialDownloadService.instance.downloadMaterial({
      'id': '99999',
      'title': 'Materi Server Tak Terjangkau',
      'file_name': 'uji.pdf',
      'file_type': 'PDF',
      'file_path': 'https://127.0.0.1:1/nonexistent.pdf',
    });

    expect(result.success, isFalse);
  });

  test('MonitoringCalculator.buildFormattedMonitoringBody avoids duplicate 5. numbering', () {
    final body = MonitoringCalculator.buildFormattedMonitoringBody({
      'judul': 'Monitoring Uji',
      'target_value': 10,
      'actual_value': 5,
      'target_unit': 'ha',
      'field_facts': 'Fakta lapangan',
    });

    expect(RegExp(r'^5\. ', multiLine: true).allMatches(body).length, 1);
    expect(body.contains('5b. Perbandingan Target & Hasil'), isTrue);
    expect(body.contains('12. Dokumentasi'), isTrue);
  });
}
