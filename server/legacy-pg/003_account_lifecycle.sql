-- One-time codes are also used to confirm a phone change and an account
-- deletion. A code is only valid for the purpose it was issued for.
ALTER TABLE mobile_otp_challenges
  ADD COLUMN IF NOT EXISTS purpose text NOT NULL DEFAULT 'login',
  ADD COLUMN IF NOT EXISTS user_id uuid REFERENCES mobile_users(id) ON DELETE CASCADE,
  ADD COLUMN IF NOT EXISTS target_phone text,
  ADD COLUMN IF NOT EXISTS reauth_hash char(64),
  ADD COLUMN IF NOT EXISTS reauth_expires_at timestamptz,
  ADD COLUMN IF NOT EXISTS reauth_used_at timestamptz;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'mobile_otp_purpose_check') THEN
    ALTER TABLE mobile_otp_challenges
      ADD CONSTRAINT mobile_otp_purpose_check
      CHECK (purpose IN ('login', 'phone_current', 'phone_new', 'delete'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'mobile_otp_target_phone_check') THEN
    ALTER TABLE mobile_otp_challenges
      ADD CONSTRAINT mobile_otp_target_phone_check
      CHECK (target_phone IS NULL OR target_phone ~ '^\+91[0-9]{10}$');
  END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS mobile_otp_reauth_idx
  ON mobile_otp_challenges(reauth_hash) WHERE reauth_hash IS NOT NULL;
CREATE INDEX IF NOT EXISTS mobile_otp_created_idx ON mobile_otp_challenges(created_at);

-- A deleted account gives up its phone number so the number can sign up again.
ALTER TABLE mobile_users ALTER COLUMN phone DROP NOT NULL;
ALTER TABLE mobile_users ADD COLUMN IF NOT EXISTS deleted_at timestamptz;

-- Evidence that a deletion was requested and when it was carried out. It holds
-- no phone number or name.
CREATE TABLE IF NOT EXISTS account_deletions (
  id uuid PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES mobile_users(id),
  role text NOT NULL CHECK (role IN ('worker', 'business')),
  requested_at timestamptz NOT NULL,
  completed_at timestamptz
);
