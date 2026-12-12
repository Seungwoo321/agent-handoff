BEGIN;
CREATE ROLE agent_handoff_reader NOLOGIN;
CREATE ROLE agent_handoff_operator NOLOGIN;
GRANT agent_handoff_client TO agent_handoff_operator;

-- Rename the state engine; only the checked entry points remain public to roles.
ALTER FUNCTION handoff.command(text,jsonb) RENAME TO state_engine;
REVOKE EXECUTE ON FUNCTION handoff.state_engine(text,jsonb) FROM agent_handoff_client;
CREATE FUNCTION handoff.command(op text, p jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF op IN ('create','takeover','unblock')
      AND session_user <> current_user
      AND NOT pg_has_role(session_user,'agent_handoff_operator','USAGE') THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='operator_role_required';
  END IF;
  RETURN handoff.state_engine(op,p);
END;
$$;
REVOKE ALL ON FUNCTION handoff.command(text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION handoff.command(text,jsonb) TO agent_handoff_client;

CREATE FUNCTION handoff.read_task(op text, p jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF op IS NULL OR op NOT IN ('get','list') THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='read_only';
  END IF;
  RETURN handoff.state_engine(op,p);
END;
$$;
REVOKE ALL ON FUNCTION handoff.read_task(text,jsonb) FROM PUBLIC;
GRANT USAGE ON SCHEMA handoff TO agent_handoff_reader;
GRANT EXECUTE ON FUNCTION handoff.read_task(text,jsonb) TO agent_handoff_reader, agent_handoff_client;

CREATE TABLE handoff.schema_migrations (version integer PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now());
INSERT INTO handoff.schema_migrations(version) VALUES (1),(2);
COMMIT;
