CREATE TABLE IF NOT EXISTS admin_users (
  id uuid PRIMARY KEY,
  email text NOT NULL UNIQUE CHECK (email = lower(email)),
  display_name text NOT NULL CHECK (char_length(display_name) BETWEEN 1 AND 120),
  role text NOT NULL CHECK (role IN ('super_admin', 'operations_admin', 'finance_admin', 'support_admin')),
  permissions text[] NOT NULL DEFAULT '{}',
  password_hash text NOT NULL,
  mfa_secret_encrypted bytea NOT NULL,
  is_active boolean NOT NULL DEFAULT true,
  failed_login_count integer NOT NULL DEFAULT 0 CHECK (failed_login_count >= 0),
  locked_until timestamptz,
  last_login_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS admin_sessions (
  token_hash char(64) PRIMARY KEY,
  csrf_hash char(64) NOT NULL,
  admin_id uuid NOT NULL REFERENCES admin_users(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  revoked_at timestamptz,
  CHECK (expires_at > created_at)
);
CREATE INDEX IF NOT EXISTS admin_sessions_admin_id_idx ON admin_sessions(admin_id);
CREATE INDEX IF NOT EXISTS admin_sessions_expiry_idx ON admin_sessions(expires_at);

CREATE TABLE IF NOT EXISTS admin_mfa_challenges (
  challenge_hash char(64) PRIMARY KEY,
  admin_id uuid NOT NULL REFERENCES admin_users(id) ON DELETE CASCADE,
  failed_attempts integer NOT NULL DEFAULT 0 CHECK (failed_attempts BETWEEN 0 AND 5),
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  consumed_at timestamptz,
  CHECK (expires_at > created_at)
);
CREATE INDEX IF NOT EXISTS admin_mfa_challenges_expiry_idx ON admin_mfa_challenges(expires_at);

CREATE TABLE IF NOT EXISTS admin_auth_throttles (
  key_hash char(64) PRIMARY KEY,
  failed_attempts integer NOT NULL DEFAULT 0,
  window_started_at timestamptz NOT NULL,
  locked_until timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS skills (
  id text PRIMARY KEY CHECK (id ~ '^[A-Za-z][A-Za-z0-9_]{1,39}$'),
  names jsonb NOT NULL CHECK (jsonb_typeof(names) = 'object'),
  category text NOT NULL CHECK (category ~ '^[a-z][a-z0-9_]{1,39}$'),
  display_order integer NOT NULL DEFAULT 0 CHECK (display_order BETWEEN 0 AND 9999),
  is_active boolean NOT NULL DEFAULT true,
  mobile_supported boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS skills_catalog_idx ON skills(is_active, mobile_supported, display_order, id);

CREATE TABLE IF NOT EXISTS admin_audit_events (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  admin_id uuid REFERENCES admin_users(id) ON DELETE SET NULL,
  actor_email text NOT NULL,
  action text NOT NULL CHECK (char_length(action) BETWEEN 1 AND 120),
  target_type text NOT NULL CHECK (char_length(target_type) BETWEEN 1 AND 80),
  target_id text NOT NULL CHECK (char_length(target_id) BETWEEN 1 AND 120),
  changes jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(changes) = 'object'),
  correlation_id uuid NOT NULL,
  occurred_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS admin_audit_events_time_idx ON admin_audit_events(occurred_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS admin_audit_events_target_idx ON admin_audit_events(target_type, target_id, occurred_at DESC);

CREATE OR REPLACE FUNCTION reject_admin_audit_mutation() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'admin audit events are append-only';
END;
$$;
DROP TRIGGER IF EXISTS admin_audit_events_immutable ON admin_audit_events;
CREATE TRIGGER admin_audit_events_immutable
  BEFORE UPDATE OR DELETE ON admin_audit_events
  FOR EACH ROW EXECUTE FUNCTION reject_admin_audit_mutation();

INSERT INTO skills(id, names, category, display_order, is_active, mobile_supported) VALUES
  ('electrician', '{"en":"Electrician","hi":"इलेक्ट्रीशियन","kn":"ಎಲೆಕ್ಟ್ರಿಷಿಯನ್","ta":"எலக்ட்ரீஷியன்","te":"ఎలక్ట్రీషియన్"}', 'trades', 10, true, true),
  ('plumber', '{"en":"Plumber","hi":"प्लंबर","kn":"ಪ್ಲಂಬರ್","ta":"பிளம்பர்","te":"ప్లంబర్"}', 'trades', 20, true, true),
  ('painter', '{"en":"Painter","hi":"पेंटर","kn":"ಪೇಂಟರ್","ta":"பெயிண்டர்","te":"పెయింటర్"}', 'trades', 30, true, true),
  ('carpenter', '{"en":"Carpenter","hi":"बढ़ई","kn":"ಬಡಗಿ","ta":"தச்சர்","te":"వడ్రంగి"}', 'trades', 40, true, true),
  ('mason', '{"en":"Mason","hi":"राजमिस्त्री","kn":"ಗಾರೆ ಕೆಲಸಗಾರ","ta":"கொத்தனார்","te":"తాపీ మేస్త్రీ"}', 'construction', 50, true, true),
  ('constructionWorker', '{"en":"Construction Worker","hi":"निर्माण मज़दूर","kn":"ಕಟ್ಟಡ ಕಾರ್ಮಿಕ","ta":"கட்டுமானத் தொழிலாளி","te":"నిర్మాణ కార్మికుడు"}', 'construction', 60, true, true),
  ('welder', '{"en":"Welder","hi":"वेल्डर","kn":"ವೆಲ್ಡರ್","ta":"வெல்டர்","te":"వెల్డర్"}', 'trades', 70, true, true),
  ('driver', '{"en":"Driver","hi":"ड्राइवर","kn":"ಚಾಲಕ","ta":"ஓட்டுநர்","te":"డ్రైవర్"}', 'transport', 80, true, true),
  ('cleaning', '{"en":"Cleaner","hi":"सफ़ाई कर्मी","kn":"ಸ್ವಚ್ಛತಾ ಕೆಲಸಗಾರ","ta":"துப்புரவாளர்","te":"శుభ్రపరిచేవారు"}', 'services', 90, true, true),
  ('gardener', '{"en":"Gardener","hi":"माली","kn":"ತೋಟಗಾರ","ta":"தோட்டக்காரர்","te":"తోటమాలి"}', 'services', 100, true, true),
  ('helper', '{"en":"Helper","hi":"मज़दूर","kn":"ಸಹಾಯಕ","ta":"உதவியாளர்","te":"సహాయకుడు"}', 'services', 110, true, true),
  ('loading', '{"en":"Loader","hi":"लोडर","kn":"ಲೋಡರ್","ta":"சுமை தூக்குபவர்","te":"లోడర్"}', 'logistics', 120, true, true),
  ('mechanic', '{"en":"Mechanic","hi":"मैकेनिक","kn":"ಮೆಕ್ಯಾನಿಕ್","ta":"மெக்கானிக்","te":"మెకానిక్"}', 'trades', 130, true, true),
  ('farm', '{"en":"Agricultural Worker","hi":"खेतिहर मज़दूर","kn":"ಕೃಷಿ ಕಾರ್ಮಿಕ","ta":"விவசாயத் தொழிலாளி","te":"వ్యవసాయ కార్మికుడు"}', 'agriculture', 140, true, true)
ON CONFLICT (id) DO NOTHING;
