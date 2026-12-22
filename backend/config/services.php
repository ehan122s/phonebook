<?php

return [

    'fonnte' => [
        'token' => env('FONNTE_TOKEN'),
    ],

    'google' => [
        'client_id' => env('GOOGLE_CLIENT_ID', '52603373586-p0qmjt8fjp45bo4ju6da1nlud09e2d76.apps.googleusercontent.com'),
        'allowed_client_ids' => array_filter(array_map('trim', explode(',', (string) env(
            'GOOGLE_ALLOWED_CLIENT_IDS',
            '52603373586-p0qmjt8fjp45bo4ju6da1nlud09e2d76.apps.googleusercontent.com,52603373586-iv996p86tugj1e4nnldh994p3cec4j7n.apps.googleusercontent.com,52603373586-50s66kj1332j7mu6o4ilv0dk1sga1jjt.apps.googleusercontent.com,52603373586-tma5jfqqsv3m21on71c8k482i5pap8ti.apps.googleusercontent.com'
        )))),
    ],

    'discord' => [
        'report_webhook_url' => env('DISCORD_REPORT_WEBHOOK_URL') ?: env('DISCORD_BUG_WEBHOOK_URL'),
        'bot_token' => env('DISCORD_BOT_TOKEN'),
        'guild_id' => env('DISCORD_GUILD_ID'),
        'channel_id' => env('DISCORD_BUG_CHANNEL_ID') ?: env('DISCORD_CHANNEL_ID'),
        'bug_channel_id' => env('DISCORD_BUG_CHANNEL_ID') ?: env('DISCORD_CHANNEL_ID'),
        'update_channel_id' => env('DISCORD_UPDATE_CHANNEL_ID'),
        'public_key' => env('DISCORD_PUBLIC_KEY'),
        'developer_role_id' => env('DISCORD_DEVELOPER_ROLE_ID'),
        'allowed_developer_ids' => array_values(array_filter(array_map('trim', explode(',', (string) env('DISCORD_ALLOWED_DEVELOPER_IDS', ''))))),
    ],

    /*
    |--------------------------------------------------------------------------
    | Third Party Services
    |--------------------------------------------------------------------------
    */

    'postmark' => [
        'key' => env('POSTMARK_API_KEY'),
    ],

    'brevo' => [
        'key' => env('BREVO_API_KEY'),
        'sender_email' => env('BREVO_SENDER_EMAIL'),
        'sender_name' => env('BREVO_SENDER_NAME', 'Phonebook Kehutanan'),
    ],

    'resend' => [
        'key' => env('RESEND_API_KEY'),
    ],

    'ses' => [
        'key' => env('AWS_ACCESS_KEY_ID'),
        'secret' => env('AWS_SECRET_ACCESS_KEY'),
        'region' => env('AWS_DEFAULT_REGION', 'us-east-1'),
    ],

    'slack' => [
        'notifications' => [
            'bot_user_oauth_token' => env('SLACK_BOT_USER_OAUTH_TOKEN'),
            'channel' => env('SLACK_BOT_USER_DEFAULT_CHANNEL'),
        ],
    ],

    'imagekit' => [
        'public_key' => env('IMAGEKIT_PUBLIC_KEY'),
        'private_key' => env('IMAGEKIT_PRIVATE_KEY'),
        'url_endpoint' => env('IMAGEKIT_URL_ENDPOINT'),
        'folder' => env('IMAGEKIT_FOLDER', '/phonebook/reports'),
        'upload_endpoint' => env('IMAGEKIT_UPLOAD_ENDPOINT', 'https://upload.imagekit.io/api/v1/files/upload'),
        'api_endpoint' => env('IMAGEKIT_API_ENDPOINT', 'https://api.imagekit.io/v1'),
    ],

    'supabase' => [
        'url' => env('SUPABASE_URL'),
        'service_role_key' => env('SUPABASE_SERVICE_ROLE_KEY'),
        'anon_key' => env('SUPABASE_ANON_KEY'),
        'jwt_secret' => env('SUPABASE_JWT_SECRET'),
        'storage_bucket' => env('SUPABASE_STORAGE_BUCKET', 'reports'),
        'storage_public' => filter_var(env('SUPABASE_STORAGE_PUBLIC', false), FILTER_VALIDATE_BOOLEAN),
        'signed_url_expires' => (int) env('SUPABASE_SIGNED_URL_EXPIRES', 300),
    ],

    'groq' => [
        'api_key' => env('GROQ_API_KEY'),
        'model' => env('GROQ_MODEL', 'openai/gpt-oss-120b'),
        'fallback_model' => env('GROQ_FALLBACK_MODEL', 'llama-3.1-8b-instant'),
        'fallback_models' => env('GROQ_FALLBACK_MODELS', 'llama-3.3-70b-versatile,meta-llama/llama-4-scout-17b-16e-instruct,llama-3.1-8b-instant'),
        'base_url' => env('GROQ_BASE_URL', 'https://api.groq.com/openai/v1'),
        'timeout' => (int) env('GROQ_TIMEOUT', 25),
        'expected_users' => max(1, (int) env('AI_EXPECTED_USERS', 60)),
        'daily_pool_limit' => max(1, (int) env('AI_DAILY_POOL_LIMIT', 3000)),
        'daily_limit' => max(
            1,
            (int) env(
                'AI_DAILY_LIMIT',
                intdiv(
                    max(1, (int) env('AI_DAILY_POOL_LIMIT', 3000)),
                    max(1, (int) env('AI_EXPECTED_USERS', 60))
                )
            )
        ),
        // Provider cadangan gratis (Google Gemini OpenAI-compatible atau Cerebras/OpenRouter)
        'gemini_api_key' => env('GEMINI_API_KEY'),
        'gemini_model' => env('GEMINI_MODEL', 'gemini-3.8-flash'),
        'gemini_base_url' => env('GEMINI_OPENAI_BASE_URL', 'https://generativelanguage.googleapis.com/v1beta/openai'),
        'secondary_api_key' => env('AI_SECONDARY_API_KEY'),
        'secondary_model' => env('AI_SECONDARY_MODEL'),
        'secondary_base_url' => env('AI_SECONDARY_BASE_URL'),
    ],

];
