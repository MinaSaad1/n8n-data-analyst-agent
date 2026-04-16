-- Run these in your Supabase SQL Editor before activating the workflows.

-- 1. Read-only role used by list_schema, get_table_definition, run_sql
CREATE ROLE n8n_readonly LOGIN PASSWORD 'CHANGE_ME_STRONG_PASSWORD';
GRANT CONNECT ON DATABASE postgres TO n8n_readonly;
GRANT USAGE ON SCHEMA public TO n8n_readonly;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO n8n_readonly;
ALTER DEFAULT PRIVILEGES IN SCHEMA public
  GRANT SELECT ON TABLES TO n8n_readonly;
-- repeat for any other schemas you want exposed:
-- GRANT USAGE ON SCHEMA <schema> TO n8n_readonly;
-- GRANT SELECT ON ALL TABLES IN SCHEMA <schema> TO n8n_readonly;

-- 2. Trigram extension for fuzzy schema-doc search (gap #10)
CREATE EXTENSION IF NOT EXISTS pg_trgm;

-- 3. Optional human-curated schema documentation table (gap #10)
CREATE TABLE IF NOT EXISTS public.schema_docs (
  id BIGSERIAL PRIMARY KEY,
  table_name      TEXT NOT NULL,
  column_name     TEXT,
  business_description TEXT,
  sample_values   TEXT
);
CREATE INDEX IF NOT EXISTS schema_docs_trgm_desc
  ON public.schema_docs USING gin (business_description gin_trgm_ops);
GRANT SELECT ON public.schema_docs TO n8n_readonly;

-- Seed example (delete and replace with your real docs):
-- INSERT INTO public.schema_docs (table_name, column_name, business_description, sample_values) VALUES
--   ('NHRA_Bahrain_Temporary_Importation_Medicine_List', 'PHARMACEUTICAL FORM',
--    'The dosage form of the medicine (tablet, capsule, syrup, etc.). Use for grouping by form factor.',
--    'TABLET, CAPSULE, SYRUP, INJECTION');

-- 4. Postgres Chat Memory table (auto-created by n8n on first use,
--    but ensure the memory credential has DDL rights or pre-create it):
CREATE TABLE IF NOT EXISTS public.n8n_chat_histories (
  id          BIGSERIAL PRIMARY KEY,
  session_id  TEXT NOT NULL,
  message     JSONB NOT NULL
);
CREATE INDEX IF NOT EXISTS n8n_chat_histories_session_idx
  ON public.n8n_chat_histories (session_id);
-- Memory needs a writable credential (NOT n8n_readonly).
-- Use your existing full-access Supabase Postgres user for the Memory node only.
