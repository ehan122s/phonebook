<!DOCTYPE html>
<html lang="id">
<head>
  <meta charset="UTF-8">
  <title>Kode Verifikasi Email</title>
</head>
<body style="margin:0;padding:0;background-color:#f4f8f5;font-family:Arial,Helvetica,sans-serif;color:#26352d;">
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="padding:32px 16px;">
    <tr>
      <td align="center">
        <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="max-width:520px;background:#ffffff;border-radius:18px;border:1px solid #dcefe2;overflow:hidden;">
          <tr>
            <td style="background:#086b45;padding:24px 28px;text-align:center;">
              <h1 style="margin:0;font-size:20px;letter-spacing:1.5px;color:#ffffff;">PHONEBOOK KEHUTANAN</h1>
              <p style="margin:6px 0 0 0;font-size:13px;color:#dcefe2;">Verifikasi Alamat Email Akun</p>
            </td>
          </tr>
          <tr>
            <td style="padding:28px;">
              <p style="margin:0 0 14px 0;font-size:15px;line-height:1.6;">
                Halo <strong>{{ $recipientName }}</strong>,
              </p>
              <p style="margin:0 0 20px 0;font-size:15px;line-height:1.6;color:#425249;">
                Gunakan kode verifikasi berikut untuk mengaktifkan akun Phonebook Kehutanan Anda:
              </p>
              <div style="background:#f0f8f3;border:1.5px dashed #21834a;border-radius:14px;padding:18px;text-align:center;margin:0 0 22px 0;">
                <span style="font-size:32px;font-weight:bold;letter-spacing:10px;color:#064e38;">{{ $code }}</span>
              </div>
              <p style="margin:0 0 10px 0;font-size:14px;line-height:1.5;color:#425249;">
                Kode ini berlaku selama <strong>{{ $expiresInMinutes }} menit</strong>. Demi keamanan akun Anda, jangan bagikan kode ini kepada siapapun.
              </p>
              <p style="margin:0;font-size:13px;line-height:1.5;color:#6f7d75;">
                Jika Anda tidak merasa melakukan pendaftaran akun, abaikan email ini.
              </p>
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>
