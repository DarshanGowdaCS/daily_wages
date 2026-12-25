CREATE TABLE IF NOT EXISTS mobile_users (
  id uuid PRIMARY KEY,
  phone text NOT NULL UNIQUE CHECK (phone ~ '^\+91[0-9]{10}$'),
  role text NOT NULL CHECK (role IN ('worker', 'business')),
  display_name text NOT NULL DEFAULT '' CHECK (char_length(display_name) <= 120),
  language text NOT NULL DEFAULT 'en' CHECK (language IN ('en', 'hi', 'kn', 'ta', 'te')),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'blocked', 'deleted')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  last_login_at timestamptz
);
CREATE INDEX IF NOT EXISTS mobile_users_role_status_idx ON mobile_users(role, status);

CREATE TABLE IF NOT EXISTS mobile_otp_challenges (
  id uuid PRIMARY KEY,
  phone text NOT NULL CHECK (phone ~ '^\+91[0-9]{10}$'),
  role text NOT NULL CHECK (role IN ('worker', 'business')),
  code_hash char(64) NOT NULL,
  failed_attempts integer NOT NULL DEFAULT 0 CHECK (failed_attempts BETWEEN 0 AND 5),
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  consumed_at timestamptz,
  CHECK (expires_at > created_at)
);
CREATE INDEX IF NOT EXISTS mobile_otp_phone_idx ON mobile_otp_challenges(phone, created_at DESC);

CREATE TABLE IF NOT EXISTS mobile_sessions (
  id uuid PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES mobile_users(id) ON DELETE CASCADE,
  access_hash char(64) NOT NULL UNIQUE,
  refresh_hash char(64) NOT NULL UNIQUE,
  previous_refresh_hash char(64),
  created_at timestamptz NOT NULL DEFAULT now(),
  access_expires_at timestamptz NOT NULL,
  refresh_expires_at timestamptz NOT NULL,
  revoked_at timestamptz
);
CREATE INDEX IF NOT EXISTS mobile_sessions_user_idx ON mobile_sessions(user_id);
CREATE INDEX IF NOT EXISTS mobile_sessions_previous_refresh_idx ON mobile_sessions(previous_refresh_hash);

CREATE TABLE IF NOT EXISTS workers (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id uuid NOT NULL UNIQUE REFERENCES mobile_users(id) ON DELETE CASCADE,
  available boolean NOT NULL DEFAULT false,
  allow_contact boolean NOT NULL DEFAULT true,
  listed boolean NOT NULL DEFAULT true,
  latitude double precision CHECK (latitude BETWEEN -90 AND 90),
  longitude double precision CHECK (longitude BETWEEN -180 AND 180),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS workers_search_idx ON workers(latitude, longitude) WHERE listed AND available;

CREATE TABLE IF NOT EXISTS worker_skills (
  worker_id bigint NOT NULL REFERENCES workers(id) ON DELETE CASCADE,
  skill_id text NOT NULL REFERENCES skills(id),
  PRIMARY KEY (worker_id, skill_id)
);
CREATE INDEX IF NOT EXISTS worker_skills_skill_idx ON worker_skills(skill_id, worker_id);

CREATE TABLE IF NOT EXISTS businesses (
  user_id uuid PRIMARY KEY REFERENCES mobile_users(id) ON DELETE CASCADE,
  business_name text NOT NULL DEFAULT '' CHECK (char_length(business_name) <= 160),
  address text NOT NULL DEFAULT '' CHECK (char_length(address) <= 300),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS subscription_plans (
  id text PRIMARY KEY CHECK (id ~ '^[a-z][a-z0-9_]{1,39}$'),
  name text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 80),
  price_inr integer NOT NULL CHECK (price_inr >= 0),
  duration_days integer NOT NULL CHECK (duration_days > 0),
  contact_limit integer CHECK (contact_limit IS NULL OR contact_limit > 0),
  benefits jsonb NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(benefits) = 'array'),
  recommended boolean NOT NULL DEFAULT false,
  is_active boolean NOT NULL DEFAULT true,
  display_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Starting catalogue; administrators edit these rows, so review before production.
INSERT INTO subscription_plans(id, name, price_inr, duration_days, contact_limit, benefits, recommended, display_order) VALUES
  ('monthly', 'Monthly', 199, 30, NULL, '["Call any available worker"]', false, 10),
  ('quarterly', 'Quarterly', 499, 90, NULL, '["Call any available worker","Save 16%"]', true, 20),
  ('yearly', 'Yearly', 1499, 365, NULL, '["Call any available worker","Best value"]', false, 30)
ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS purchases (
  id uuid PRIMARY KEY,
  business_id uuid NOT NULL REFERENCES mobile_users(id),
  plan_id text NOT NULL REFERENCES subscription_plans(id),
  plan_name text NOT NULL,
  duration_days integer NOT NULL CHECK (duration_days > 0),
  contact_limit integer CHECK (contact_limit IS NULL OR contact_limit > 0),
  amount_inr integer NOT NULL CHECK (amount_inr >= 0),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'paid', 'failed', 'cancelled')),
  idempotency_key text NOT NULL CHECK (char_length(idempotency_key) BETWEEN 8 AND 100),
  created_at timestamptz NOT NULL,
  settled_at timestamptz,
  UNIQUE (business_id, idempotency_key)
);
CREATE INDEX IF NOT EXISTS purchases_pending_idx ON purchases(created_at) WHERE status = 'pending';

CREATE TABLE IF NOT EXISTS subscriptions (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  business_id uuid NOT NULL REFERENCES mobile_users(id),
  purchase_id uuid UNIQUE REFERENCES purchases(id),
  plan_id text NOT NULL REFERENCES subscription_plans(id),
  plan_name text NOT NULL,
  price_inr integer NOT NULL CHECK (price_inr >= 0),
  duration_days integer NOT NULL CHECK (duration_days > 0),
  contact_limit integer CHECK (contact_limit IS NULL OR contact_limit > 0),
  starts_at timestamptz NOT NULL,
  expires_at timestamptz NOT NULL,
  cancelled_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (expires_at > starts_at)
);
CREATE INDEX IF NOT EXISTS subscriptions_business_idx ON subscriptions(business_id, id DESC);

CREATE TABLE IF NOT EXISTS contact_events (
  subscription_id bigint NOT NULL REFERENCES subscriptions(id),
  worker_id bigint NOT NULL REFERENCES workers(id) ON DELETE CASCADE,
  first_contacted_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (subscription_id, worker_id)
);
