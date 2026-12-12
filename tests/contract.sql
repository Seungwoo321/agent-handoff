-- Run only on an isolated PostgreSQL/Neon test branch. Rolls back its synthetic task.
BEGIN;
DO $$
DECLARE
  k1 text := '10000000-0000-4000-8000-000000000001';
  k2 text := '10000000-0000-4000-8000-000000000002';
  k3 text := '10000000-0000-4000-8000-000000000003';
  key jsonb := '{"project":"contract-test","task":"resume"}';
  def jsonb := jsonb_build_object('repo','example.org/sample/project','target','main',
      'base_sha',repeat('a',40),'design_ref','docs/design.md@v1','goal','Test a handoff','done_when','Merged and verified');
  row jsonb;
BEGIN
  row := handoff.command('create',key||def);
  PERFORM handoff.command('create',def||'{"project":"contract-test-two","task":"resume"}');
  IF jsonb_array_length(handoff.read_task('list', '{"project":"contract-test"}')) <> 1
     OR handoff.read_task('get', '{"project":"contract-test-two","task":"resume"}')->>'status' <> 'ready' THEN
    RAISE EXCEPTION 'project lookup boundary failed';
  END IF;
  IF row->>'status' <> 'ready' OR row ? 'lease_hash' THEN RAISE EXCEPTION 'create contract'; END IF;
  row := handoff.command('create',key||def);
  BEGIN
    PERFORM handoff.command('create',key||def||'{"goal":"other"}');
    RAISE EXCEPTION 'conflicting definition was accepted' USING ERRCODE='XX000';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'task_definition_conflict' THEN RAISE; END IF;
  END;
  row := handoff.command('claim',key||jsonb_build_object('lease',k1,'holder','one','platform','codex-mac'));
  IF row->>'epoch' <> '1' THEN RAISE EXCEPTION 'first claim'; END IF;
  row := handoff.command('claim',key||jsonb_build_object('lease',k1,'holder','one','platform','codex-mac'));
  IF row->>'epoch' <> '1' THEN RAISE EXCEPTION 'claim retry increments epoch'; END IF;
  BEGIN
    PERFORM handoff.command('claim',key||jsonb_build_object('lease',k2,'holder','two','platform','claude-linux'));
    RAISE EXCEPTION 'double claim was accepted' USING ERRCODE='XX000';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'task_not_ready' THEN RAISE; END IF;
  END;
  row := handoff.command('checkpoint',key||jsonb_build_object('lease',k1,'epoch',1,'next_step','Finish checks','checkpoint_sha',repeat('b',40)));
  IF row->>'checkpoint_sha' <> repeat('b',40) THEN RAISE EXCEPTION 'checkpoint missing'; END IF;
  BEGIN
    PERFORM handoff.command('takeover',key||jsonb_build_object('lease',k2,'epoch',1,'holder','two','platform','claude-linux','notice_ref','test-notice'));
    RAISE EXCEPTION 'early takeover was accepted' USING ERRCODE='XX000';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'takeover_not_eligible' THEN RAISE; END IF;
  END;
  UPDATE handoff.tasks SET last_seen=now()-interval '2 hours 1 second' WHERE project='contract-test' AND task='resume';
  BEGIN
    PERFORM handoff.command('takeover',key||jsonb_build_object('lease',k2,'epoch',1,'holder','two','platform','claude-linux'));
    RAISE EXCEPTION 'takeover without notice accepted' USING ERRCODE='XX000';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'takeover_not_eligible' THEN RAISE; END IF;
  END;
  row := handoff.command('takeover',key||jsonb_build_object('lease',k2,'epoch',1,'holder','two','platform','claude-linux','notice_ref','test-notice'));
  IF row->>'epoch' <> '2' OR row->>'checkpoint_sha' IS NOT NULL THEN RAISE EXCEPTION 'takeover did not reset abandoned checkpoint'; END IF;
  BEGIN
    PERFORM handoff.command('heartbeat',key||jsonb_build_object('lease',k1,'epoch',1));
    RAISE EXCEPTION 'stale worker could write' USING ERRCODE='XX000';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'lease_no_longer_current' THEN RAISE; END IF;
  END;
  row := handoff.command('block',key||jsonb_build_object('lease',k2,'epoch',2,'next_step','Wait for native checks'));
  IF row->>'status' <> 'blocked' THEN RAISE EXCEPTION 'block failed'; END IF;
  row := handoff.command('unblock',key||'{"epoch":2,"next_step":"Native lane available"}');
  IF row->>'status' <> 'ready' OR row->>'epoch' <> '3' THEN RAISE EXCEPTION 'unblock failed'; END IF;
  row := handoff.command('claim',key||jsonb_build_object('lease',k3,'holder','three','platform','native'));
  row := handoff.command('finish',key||jsonb_build_object('lease',k3,'epoch',4,'merge_sha',repeat('c',40),'evidence','https://example.org/pull/1'));
  IF row->>'status' <> 'done' THEN RAISE EXCEPTION 'finish failed'; END IF;
  row := handoff.command('finish',key||jsonb_build_object('lease',k3,'epoch',4,'merge_sha',repeat('c',40),'evidence','https://example.org/pull/1'));
  IF row->>'status' <> 'done' THEN RAISE EXCEPTION 'duplicate finish failed'; END IF;
  row := handoff.read_task('get',key);
  IF row->>'status' <> 'done' OR row ? 'lease_hash' THEN RAISE EXCEPTION 'read projection unsafe'; END IF;
  IF has_function_privilege('agent_handoff_reader','handoff.command(text,jsonb)','EXECUTE')
      OR has_table_privilege('agent_handoff_client','handoff.tasks','UPDATE') THEN
    RAISE EXCEPTION 'runtime access too broad';
  END IF;
END;
$$;
ROLLBACK;
