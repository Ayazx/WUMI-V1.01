# Wumi Health — Resend & Supabase Auth Email Templates

## 1. Supabase Auth Templates (`supabase/templates/*.html`)
Wired in `supabase/config.toml` for local dev and ready to paste into **Supabase Dashboard → Authentication → Email Templates** (when Resend is configured as Custom SMTP):

- **SMTP Settings (Supabase → Auth → SMTP Settings):**
  - Host: `smtp.resend.com`
  - Port: `465` (SSL) or `587` (STARTTLS)
  - Username: `resend`
  - Password: `<RESEND_API_KEY>`
  - Sender email: `noreply@wumihealth.com` (verified domain in Resend)
  - Sender name: `Wumi Health`
- **Templates:**
  1. `confirmation.html` → **Confirm signup** (`{{ .Token }}`, `{{ .ConfirmationURL }}`)
  2. `recovery.html` → **Reset password** (`{{ .Token }}`, `{{ .ConfirmationURL }}`)
  3. `invite.html` → **Invite user** (`{{ .ConfirmationURL }}`, `{{ .Token }}`)
  4. `magic_link.html` → **Magic Link** (`{{ .Token }}`, `{{ .ConfirmationURL }}`)
  5. `email_change.html` → **Change Email Address** (`{{ .Token }}`, `{{ .NewEmail }}`, `{{ .ConfirmationURL }}`)
  6. `reauthentication.html` → **Reauthentication** (`{{ .Token }}`)

## 2. Resend Dashboard / API Templates (`supabase/templates/resend/*.html`)
Use these when sending directly via `https://api.resend.com/emails` or Resend Templates (`{{{VARIABLE}}}` syntax). **All templates are strictly Zero-PHI**:
- `verification.html`: `{{{TOKEN}}}`, `{{{CONFIRMATION_URL}}}`
- `staff-invite.html`: `{{{FACILITY_NAME}}}`, `{{{ROLE_LABEL}}}`, `{{{INVITE_URL}}}`, `{{{TOKEN}}}`
- `appointment-confirmation.html`: `{{{FACILITY_NAME}}}`, `{{{APPOINTMENT_DATE}}}`, `{{{APPOINTMENT_REF}}}`, `{{{PORTAL_URL}}}`
- `security-alert.html`: `{{{EVENT_LABEL}}}`, `{{{TIMESTAMP_UTC}}}`, `{{{SECURITY_URL}}}`
