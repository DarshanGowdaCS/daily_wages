-- One profile picture per user. photo_id is random and replaced on every upload,
-- so the public link cannot be guessed and old links stop working.
CREATE TABLE IF NOT EXISTS mobile_photos (
  user_id uuid PRIMARY KEY REFERENCES mobile_users(id) ON DELETE CASCADE,
  photo_id uuid NOT NULL UNIQUE,
  mime text NOT NULL CHECK (mime IN ('image/jpeg', 'image/png')),
  bytes bytea NOT NULL CHECK (octet_length(bytes) BETWEEN 1 AND 2097152),
  updated_at timestamptz NOT NULL DEFAULT now()
);
