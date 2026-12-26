CREATE TABLE IF NOT EXISTS deployments (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    event_key uuid UNIQUE NOT NULL,
    service varchar(40) NOT NULL CHECK (service ~ '^[a-z][a-z0-9-]{0,39}$'),
    revision varchar(40) NOT NULL CHECK (revision ~ '^[a-f0-9]{7,40}$'),
    environment text NOT NULL CHECK (environment IN ('production', 'staging')),
    status text NOT NULL CHECK (status IN ('success', 'failed', 'rolled_back')),
    duration_s integer NOT NULL CHECK (duration_s BETWEEN 1 AND 86400),
    source text NOT NULL CHECK (source IN ('sample', 'manual', 'pipeline')),
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS deployments_recent ON deployments (created_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS deployments_by_env ON deployments (environment, created_at DESC);
