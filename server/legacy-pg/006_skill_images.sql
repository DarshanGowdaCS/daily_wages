-- One picture per skill, kept apart from the catalog so list queries stay light.
CREATE TABLE IF NOT EXISTS skill_images (
  skill_id text PRIMARY KEY REFERENCES skills(id) ON DELETE CASCADE,
  mime text NOT NULL CHECK (mime IN ('image/jpeg', 'image/png', 'image/webp')),
  bytes bytea NOT NULL CHECK (octet_length(bytes) BETWEEN 1 AND 524288),
  updated_at timestamptz NOT NULL DEFAULT now()
);
