-- Use a direct PostgreSQL connection as migration owner, once per database.
BEGIN;
CREATE SCHEMA handoff;
REVOKE ALL ON SCHEMA handoff FROM PUBLIC;
CREATE ROLE agent_handoff_client NOLOGIN;

CREATE TABLE handoff.tasks (
  project text NOT NULL CHECK (project ~ '^[a-z0-9][a-z0-9_-]{0,63}$'),
  task text NOT NULL CHECK (task ~ '^[a-z0-9][a-z0-9_-]{0,63}$'),
  repo text NOT NULL CHECK (length(repo) BETWEEN 3 AND 200 AND repo ~ '^[A-Za-z0-9][A-Za-z0-9._/-]+$'),
  target text NOT NULL CHECK (length(target) BETWEEN 1 AND 150 AND target ~ '^[A-Za-z0-9][A-Za-z0-9._/-]*$'),
  base_sha text NOT NULL CHECK (base_sha ~ '^([a-f0-9]{40}|[a-f0-9]{64})$'),
  design_ref text NOT NULL CHECK (length(design_ref) BETWEEN 1 AND 220),
  goal text NOT NULL CHECK (length(goal) BETWEEN 1 AND 360),
  done_when text NOT NULL CHECK (length(done_when) BETWEEN 1 AND 600),
  status text NOT NULL DEFAULT 'ready' CHECK (status IN ('ready','running','blocked','done')),
  epoch bigint NOT NULL DEFAULT 0,
  lease_hash bytea,
  holder text CHECK (length(holder) BETWEEN 1 AND 120),
  platform text CHECK (length(platform) BETWEEN 1 AND 80),
  last_seen timestamptz,
  next_step text CHECK (length(next_step) BETWEEN 1 AND 480),
  checkpoint_sha text CHECK (checkpoint_sha ~ '^([a-f0-9]{40}|[a-f0-9]{64})$'),
  merge_sha text CHECK (merge_sha ~ '^([a-f0-9]{40}|[a-f0-9]{64})$'),
  evidence text CHECK (length(evidence) <= 320 AND evidence ~ '^https://[A-Za-z0-9.-]+(/[A-Za-z0-9._~%+/#-]*)?$'),
  notice_ref text CHECK (length(notice_ref) BETWEEN 1 AND 220),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (project, task),
  CHECK (status <> 'running' OR (lease_hash IS NOT NULL AND holder IS NOT NULL AND last_seen IS NOT NULL)),
  CHECK (status <> 'done' OR (merge_sha IS NOT NULL AND evidence IS NOT NULL))
);
CREATE INDEX tasks_by_status ON handoff.tasks (project, status, updated_at);

CREATE FUNCTION handoff.command(op text, p jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  t handoff.tasks%ROWTYPE;
  now_at timestamptz;
  secret bytea;
  response jsonb;
  expected bigint;
BEGIN
  IF op = 'list' THEN
    RETURN COALESCE((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.updated_at DESC, s.task)
      FROM (SELECT task, goal, status, updated_at FROM handoff.tasks
            WHERE project = p->>'project' ORDER BY updated_at DESC, task LIMIT 30) AS s), '[]'::jsonb);
  END IF;
  IF op = 'create' THEN
    INSERT INTO handoff.tasks(project,task,repo,target,base_sha,design_ref,goal,done_when)
    VALUES (p->>'project',p->>'task',p->>'repo',p->>'target',p->>'base_sha',p->>'design_ref',p->>'goal',p->>'done_when')
    ON CONFLICT DO NOTHING;
  END IF;
  SELECT * INTO t FROM handoff.tasks WHERE project = p->>'project' AND task = p->>'task' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='task_not_found'; END IF;
  now_at := clock_timestamp();
  IF op = 'create' AND ROW(t.repo,t.target,t.base_sha,t.design_ref,t.goal,t.done_when) IS DISTINCT FROM
     ROW(p->>'repo',p->>'target',p->>'base_sha',p->>'design_ref',p->>'goal',p->>'done_when') THEN
    RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='task_definition_conflict';
  END IF;
  IF op NOT IN ('get','create','unblock') THEN
    IF COALESCE(p->>'lease','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' THEN
      RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='lease_required';
    END IF;
    secret := sha256(convert_to(p->>'lease','UTF8'));
  END IF;
  -- A retry using the same claim key returns the original epoch.
  IF op = 'claim' AND t.status = 'running' AND t.lease_hash = secret THEN
    RETURN to_jsonb(t) - 'lease_hash';
  ELSIF op = 'claim' OR op = 'takeover' THEN
    IF op = 'takeover' AND t.status = 'running' AND t.lease_hash = secret THEN
      RETURN to_jsonb(t) - 'lease_hash';
    END IF;
    IF op='claim' AND t.status <> 'ready' THEN
      RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='task_not_ready';
    END IF;
    IF op='takeover' AND (t.status <> 'running' OR now_at < t.last_seen + interval '2 hours'
          OR NULLIF(trim(p->>'notice_ref'),'') IS NULL OR length(p->>'notice_ref') > 220
          OR t.epoch IS DISTINCT FROM (p->>'epoch')::bigint) THEN
      RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='takeover_not_eligible';
    END IF;
    UPDATE handoff.tasks SET status='running', epoch=t.epoch+1, lease_hash=secret,
      holder=p->>'holder', platform=p->>'platform', last_seen=now_at, updated_at=now_at,
      notice_ref=CASE WHEN op='takeover' THEN p->>'notice_ref' ELSE NULL END,
      checkpoint_sha=CASE WHEN op='takeover' THEN NULL ELSE t.checkpoint_sha END,
      evidence=CASE WHEN op='takeover' THEN NULL ELSE t.evidence END,
      next_step=CASE WHEN op='takeover' THEN 'Restart from the recorded Git base after checking its target.' ELSE t.next_step END
      WHERE project=t.project AND task=t.task RETURNING * INTO t;
  ELSIF op IN ('heartbeat','checkpoint','release','block','finish') THEN
    expected := (p->>'epoch')::bigint;
    IF t.epoch IS DISTINCT FROM expected OR t.lease_hash IS DISTINCT FROM secret THEN
      RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='lease_no_longer_current';
    END IF;
    IF op='finish' AND t.status='done' AND t.merge_sha=p->>'merge_sha' AND t.evidence=p->>'evidence' THEN
      RETURN to_jsonb(t) - 'lease_hash';
    END IF;
    IF t.status <> 'running' THEN RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='task_not_running'; END IF;
    IF op='finish' AND (p->>'merge_sha' IS NULL OR p->>'evidence' IS NULL) THEN
      RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='merge_evidence_required';
    END IF;
    IF op IN ('checkpoint','release','block') AND NULLIF(trim(p->>'next_step'),'') IS NULL THEN
      RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='next_step_required';
    END IF;
    UPDATE handoff.tasks SET
      status=CASE op WHEN 'finish' THEN 'done' WHEN 'release' THEN 'ready' WHEN 'block' THEN 'blocked' ELSE 'running' END,
      last_seen=now_at, updated_at=now_at,
      next_step=CASE WHEN op='finish' THEN NULL ELSE COALESCE(p->>'next_step',t.next_step) END,
      checkpoint_sha=CASE WHEN op='checkpoint' THEN p->>'checkpoint_sha' ELSE t.checkpoint_sha END,
      merge_sha=CASE WHEN op='finish' THEN p->>'merge_sha' ELSE t.merge_sha END,
      evidence=COALESCE(p->>'evidence',t.evidence),
      lease_hash=CASE WHEN op IN ('release','block') THEN NULL ELSE t.lease_hash END
      WHERE project=t.project AND task=t.task RETURNING * INTO t;
  ELSIF op = 'unblock' THEN
    -- Same workspace role; explicitly guarded by the last observed generation.
    IF t.status <> 'blocked' OR t.epoch IS DISTINCT FROM (p->>'epoch')::bigint
          OR NULLIF(trim(p->>'next_step'),'') IS NULL THEN
      RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='unblock_not_eligible';
    END IF;
    UPDATE handoff.tasks SET status='ready',epoch=t.epoch+1,next_step=p->>'next_step',updated_at=now_at
      WHERE project=t.project AND task=t.task RETURNING * INTO t;
  ELSIF op NOT IN ('get','create','unblock') THEN
    RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='unknown_operation';
  END IF;
  response := to_jsonb(t) - 'lease_hash';
  RETURN response;
END;
$$;
REVOKE ALL ON TABLE handoff.tasks FROM PUBLIC;
REVOKE ALL ON FUNCTION handoff.command(text, jsonb) FROM PUBLIC;
GRANT USAGE ON SCHEMA handoff TO agent_handoff_client;
GRANT EXECUTE ON FUNCTION handoff.command(text, jsonb) TO agent_handoff_client;
COMMIT;
