/// Standar data kepegawaian CDK Wilayah V Garut
/// Digunakan pada halaman Registrasi, Lengkapi Profil Google, Profil, dan Edit Profil.
abstract final class EmployeeConstants {
  /// Daftar status kepegawaian resmi
  static const List<String> employmentStatuses = [
    'PNS',
    'PPPK',
    'Non-ASN',
  ];

  /// Daftar jabatan terstandar di lingkungan CDK V
  static const List<String> positions = [
    'Penyuluh Kehutanan',
    'Pengelola Ekosistem Hutan (PEH)',
    'Penelaah Teknis Kebijakan',
    'Polisi Kehutanan',
    'Staf Administrasi',
    'Lainnya',
  ];

  /// Daftar unit kerja / wilayah tugas default CDK V
  static const List<String> workUnits = [
    'CDK Wilayah Garut',
    'Subbag Tata Usaha CDK V',
    'Seksi Pelayanan Teknis Kehutanan',
    'Seksi Pengelolaan DAS & RHL',
    'Wilayah Binaan Garut Utara',
    'Wilayah Binaan Garut Tengah',
    'Wilayah Binaan Garut Selatan',
  ];

  /// Nomor WhatsApp bantuan teknis / admin CDK V (format internasional tanpa +)
  static const String adminWhatsAppNumber = '6281234567890';
  static const String adminDisplayPhone = '0812-3456-7890';
  static const String adminEmail = 'cdkv.dishut@jabarprov.go.id';

  /// Versi aplikasi saat ini
  static const String appName = 'SIMPUL / Phonebook CDK V';
  static const String appVersion = '1.0.0 (Build 1)';
  static const String agencyName = 'Cabang Dinas Kehutanan Wilayah V Garut';
  static const String parentAgency = 'Dinas Kehutanan Provinsi Jawa Barat';

  /// Validasi apakah status kepegawaian mewajibkan NIP / NI PPPK 18 digit
  static bool requiresNip(String? status) {
    final s = (status ?? '').trim().toUpperCase();
    return s == 'PNS' || s == 'PPPK';
  }

  /// Normalisasi dan validasi nomor WhatsApp Indonesia (08xx / 628xx)
  static String normalizeIndonesianPhone(String input) {
    var cleaned = input.replaceAll(RegExp(r'[\s\-\(\)\.]+'), '').trim();
    if (cleaned.startsWith('+62')) {
      cleaned = '62${cleaned.substring(3)}';
    }
    return cleaned;
  }

  static String? validateIndonesianPhone(String? value, {bool required = true}) {
    final cleaned = normalizeIndonesianPhone(value ?? '');
    if (cleaned.isEmpty) {
      return required ? 'Nomor WhatsApp aktif wajib diisi.' : null;
    }
    final regex = RegExp(r'^(08|628)[0-9]{7,13}$');
    if (!regex.hasMatch(cleaned)) {
      return 'Gunakan format nomor Indonesia yang valid (diawali 08 atau 628).';
    }
    return null;
  }

  static String? validateNip(String? value, {required String employmentStatus}) {
    final cleaned = (value ?? '').replaceAll(RegExp(r'\s+'), '').trim();
    if (requiresNip(employmentStatus)) {
      if (cleaned.isEmpty) {
        return 'NIP wajib diisi 18 digit angka untuk PNS/PPPK.';
      }
      if (!RegExp(r'^\d{18}$').hasMatch(cleaned)) {
        return 'NIP / NI PPPK harus tepat 18 digit angka tanpa huruf atau simbol.';
      }
      return null;
    }
    if (cleaned.isNotEmpty && !RegExp(r'^\d{18}$').hasMatch(cleaned)) {
      return 'Jika diisi, NIP / NI PPPK harus terdiri dari 18 digit angka.';
    }
    return null;
  }

  static String? validateEmail(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) {
      return 'Email aktif wajib diisi.';
    }
    final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    if (!emailRegex.hasMatch(text)) {
      return 'Format email belum sesuai (contoh: nama@email.com).';
    }
    return null;
  }
}
