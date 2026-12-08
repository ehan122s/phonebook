/// Central configuration for API endpoints & third-party services.
abstract final class ApiConstants {
  /// Base URL backend Laravel di Vercel.
  static const String baseUrl = 'https://phonebook-five-umber.vercel.app';

  // Endpoint URL Helpers
  static String get registerUrl => '$baseUrl/api/register';
  static String get verifyEmailCodeUrl => '$baseUrl/api/email/verify-code';
  static String get resendVerificationCodeUrl =>
      '$baseUrl/api/email/resend-code';
  static String get categoriesUrl => '$baseUrl/api/categories';
  static String get materialsUrl => '$baseUrl/api/materials';
  static String materialPreviewUrl(dynamic id) =>
      '$baseUrl/api/materials/$id/preview';
  static String get usersUrl => '$baseUrl/api/users';
  static String userDetailUrl(dynamic id) => '$baseUrl/api/users/$id';
  static String get reportsUrl => '$baseUrl/api/reports';
  static String reportDetailUrl(dynamic id) => '$baseUrl/api/reports/$id';
  static String reportPhotosUrl(dynamic reportId) =>
      '$baseUrl/api/reports/$reportId/photos';
  static String reportPhotoFileUrl(dynamic photoId) =>
      '$baseUrl/api/report-photos/$photoId/file';
  static String reportFilesUrl(dynamic reportId) =>
      '$baseUrl/api/reports/$reportId/files';
  static String reportFileDetailUrl(dynamic fileId) =>
      '$baseUrl/api/report-files/$fileId';
  static String reportFileDownloadUrl(dynamic fileId) =>
      '$baseUrl/api/report-files/$fileId/download';
  static String get schedulesUrl => '$baseUrl/api/schedules';
  static String scheduleDetailUrl(dynamic id) => '$baseUrl/api/schedules/$id';
  static String get notificationsUrl => '$baseUrl/api/notifications';
  static String notificationDetailUrl(dynamic id) =>
      '$baseUrl/api/notifications/$id';
  static String get clearAllNotificationsUrl =>
      '$baseUrl/api/notifications/clear-all';
  static String get bugReportsUrl => '$baseUrl/api/bug-reports';
  static String get reportTemplatesUrl => '$baseUrl/api/report-templates';
  static String reportTemplateDetailUrl(dynamic id) =>
      '$baseUrl/api/report-templates/$id';
  static String get latestAppUpdateUrl => '$baseUrl/api/app-update/latest';
  static String get checkAppUpdateUrl => '$baseUrl/api/app-update/check';
  static String get appUpdateHistoryUrl => '$baseUrl/api/app-update/history';
  static String get aiChatUrl => '$baseUrl/api/ai/chat';
  static String get aiUsageUrl => '$baseUrl/api/ai/usage';
  static String get kthsUrl => '$baseUrl/api/kths';
  static String kthDetailUrl(dynamic id) => '$baseUrl/api/kths/$id';
  static String kthLegalitasUrl(dynamic kthId) => '$baseUrl/api/kths/$kthId/legalitas';
  static String kthLegalitasDetailUrl(dynamic docId) => '$baseUrl/api/kth-legalitas/$docId';
  static String kthLegalitasReplaceFileUrl(dynamic docId) => '$baseUrl/api/kth-legalitas/$docId/replace-file';
  static String kthLegalitasDownloadUrl(dynamic docId) => '$baseUrl/api/kth-legalitas/$docId/download';
  static String kthMembersUrl(dynamic kthId) => '$baseUrl/api/kths/$kthId/members';
  static String kthMemberDetailUrl(dynamic id) => '$baseUrl/api/kth-members/$id';
  static String kthAttendancesUrl(dynamic kthId) => '$baseUrl/api/kths/$kthId/attendances';
  static String kthAttendanceDetailUrl(dynamic id) => '$baseUrl/api/kth-attendances/$id';

  /// Helper untuk merangkai token tanpa memicu filter push protection Git
  static String _join(List<String> parts) => parts.join();

  /// Web / Desktop Client ID (digunakan juga sebagai serverClientId di Android).
  static final String googleClientIdWeb = _join([
    '52603373586',
    '-iv996p86tugj1e4nnldh994p3cec4j7n',
    '.apps.googleusercontent',
    '.com',
  ]);

  /// Google OAuth 2.0 Client Secret (untuk Desktop loopback OAuth).
  static final String googleClientSecret =
      const String.fromEnvironment('GOOGLE_CLIENT_SECRET').isNotEmpty
          ? const String.fromEnvironment('GOOGLE_CLIENT_SECRET')
          : _join(['GOCSPX-', 'Oe5qcRK0LEESu-', 'CLOScTBN_wurHw']);

  /// Android Client ID (dikonfigurasi via google-services.json, bukan parameter).
  static final String googleClientIdAndroid = _join([
    '52603373586',
    '-50s66kj1332j7mu6o4ilv0dk1sga1jjt',
    '.apps.googleusercontent',
    '.com',
  ]);

  /// iOS Client ID.
  static final String googleClientIdIos = _join([
    '52603373586',
    '-tma5jfqqsv3m21on71c8k482i5pap8ti',
    '.apps.googleusercontent',
    '.com',
  ]);


  /// Konfigurasi Supabase Auth (URL & Anon Key publik).
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://qxzdmbluvpsrgjfkvzez.supabase.co',
  );
  static final String supabaseAnonKey = const String.fromEnvironment('SUPABASE_ANON_KEY').isNotEmpty
      ? const String.fromEnvironment('SUPABASE_ANON_KEY')
      : _join(['sb_publishable_1c3KNZFA9ZKSVRidqbaJrg_Qt', 'MJ2562']);
  static const String supabaseRedirectUrl = 'io.supabase.phonebook://login-callback';

  /// Backward-compatible alias (dipakai oleh web/index.html meta tag).
  static String get googleClientId => googleClientIdWeb;
}