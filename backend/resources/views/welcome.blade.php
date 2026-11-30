<!DOCTYPE html>
<html lang="id">
    <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="google-site-verification" content="_SKbfREQ4vNu8xD-cMrsHG3GXy-zae-ZZa5fqLm2WFE" />
        <title>CDK-V — Phonebook Cabang Dinas Kehutanan Wilayah V</title>
        <style>
            :root {
                color-scheme: light dark;
                --bg: #f5f8f5;
                --card: #ffffff;
                --text: #1b241d;
                --muted: #5a695d;
                --accent: #2e7d32;
                --border: #dce5dc;
            }
            @media (prefers-color-scheme: dark) {
                :root {
                    --bg: #0f1410;
                    --card: #182019;
                    --text: #eef3ee;
                    --muted: #9eb0a1;
                    --accent: #4caf50;
                    --border: #2a372c;
                }
            }
            * { box-sizing: border-box; margin: 0; padding: 0; }
            body {
                font-family: system-ui, -apple-system, Segoe UI, Roboto, sans-serif;
                background: var(--bg);
                color: var(--text);
                min-height: 100vh;
                display: flex;
                align-items: center;
                justify-content: center;
                padding: 24px;
            }
            .card {
                width: 100%;
                max-width: 640px;
                background: var(--card);
                border: 1px solid var(--border);
                border-radius: 16px;
                padding: 32px;
                box-shadow: 0 10px 30px rgba(0, 0, 0, 0.06);
            }
            .badge {
                display: inline-block;
                font-size: 12px;
                font-weight: 600;
                color: var(--accent);
                background: rgba(46, 125, 50, 0.12);
                padding: 4px 10px;
                border-radius: 999px;
                margin-bottom: 14px;
            }
            h1 { font-size: 28px; font-weight: 700; margin-bottom: 10px; }
            p { color: var(--muted); line-height: 1.6; margin-bottom: 20px; }
            .links { display: flex; flex-wrap: wrap; gap: 14px; font-size: 14px; }
            a {
                color: var(--accent);
                text-decoration: none;
                font-weight: 600;
            }
            a:hover { text-decoration: underline; }
        </style>
    </head>
    <body>
        <main class="card">
            <span class="badge">Dinas Kehutanan Provinsi Jawa Barat</span>
            <h1>CDK-V</h1>
            <p>
                Portal resmi aplikasi <strong>CDK-V</strong> (Phonebook Cabang Dinas Kehutanan Wilayah V Garut)
                untuk pengelolaan laporan kegiatan kehutanan, jadwal lapangan, materi edukasi penyuluhan,
                dan asisten AI pelaporan.
            </p>
            <div class="links">
                <a href="/privacy-policy">Kebijakan Privasi (Privacy Policy)</a>
                <a href="/terms-of-service">Ketentuan Layanan (Terms of Service)</a>
            </div>
        </main>
    </body>
</html>
