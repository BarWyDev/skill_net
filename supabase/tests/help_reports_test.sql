-- Reports on help requests and offers (roadmap S-24): the two kinds added to the reports functions.
-- Who may report a request (a neighbour who sees it, a helper with a live offer; never the person
-- asking); the copy of the text, with the details only for an accepted helper; the threshold of
-- three residents and what each side then reads; once per text; the operator's hide and restore of
-- a request and the protection after a restore; a report on an offer (only by the person asking,
-- no threshold, the offer dismissed at once); the operator's removal and restore of an offer; both
-- operator lists; the history; and the limit of five reports shared across kinds.
-- The course branch is pinned by content_reports_test.sql, which this change leaves green.
-- Run with `npm run test:db`. Everything is rolled back at the end.

begin;
create extension if not exists pgtap with schema extensions;

select plan(102);

-- ---------------------------------------------------------------------------
-- Fixtures (as postgres)
-- ---------------------------------------------------------------------------

delete from public.profiles;
delete from public.content_moderation_events;
delete from public.skills_density_cells;
delete from public.skills_density_refreshes;
update public.skills_density_config set noise_amplitude = 0;

create temp table ids (name text primary key, user_id uuid not null);
create temp table request_ids (name text primary key, id uuid not null);
create temp table offer_ids (request text, helper text, id uuid not null, primary key (request, helper));
create temp table course_ids (name text primary key, id uuid not null);
grant select on ids, request_ids, offer_ids, course_ids to authenticated;

-- Adds an eligible resident with one skill in central Kraków: 30 days old, confirmed, consented,
-- located before tracking began. Everyone shares one 2 km square, far above k = 5.
create function pg_temp.person(p_name text, p_skill text default 'pierwsza-pomoc', p_level integer default 2)
returns uuid
language plpgsql as $$
declare
  v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email, created_at, email_confirmed_at)
  values (v_id, v_id || '@help-reports.test.local', now() - interval '30 days', now() - interval '30 days');

  insert into public.consent_events (user_id, version, source) values (v_id, '2026-10-06', 'signup');

  insert into public.profiles (user_id, location_source, location)
  values (v_id, 'pin', extensions.st_setsrid(extensions.st_makepoint(19.9366, 50.0614), 4326)::extensions.geography);

  insert into public.profile_skills (user_id, skill_slug, level) values (v_id, p_skill, p_level);
  insert into ids (name, user_id) values (p_name, v_id);

  return v_id;
end;
$$;

create function pg_temp.uid(p_name text) returns uuid
language sql as $$
  select user_id from ids where name = p_name
$$;

create function pg_temp.rid(p_name text) returns uuid
language sql as $$
  select id from request_ids where name = p_name
$$;

-- The id of a helper's offer on a request, kept from the fixture so it outlives the offer.
create function pg_temp.oid(p_request text, p_helper text) returns uuid
language sql as $$
  select id from offer_ids where request = p_request and helper = p_helper
$$;

-- Adds an open request, past create_help_request and its limit of three.
create function pg_temp.request(
  p_name text,
  p_requester text,
  p_description text,
  p_details text default null,
  p_skill text default 'pierwsza-pomoc'
) returns void
language sql as $$
  with r as (
    insert into public.help_requests (requester_id, skill_slug, description, details, expires_at)
    values (pg_temp.uid(p_requester), p_skill, p_description, p_details, now() + interval '14 days')
    returning id
  )
  insert into request_ids (name, id) select p_name, id from r
$$;

-- Adds an offer, waiting or already accepted, past offer_help and its daily limit.
create function pg_temp.offer(p_request text, p_helper text, p_note text default null, p_accepted boolean default false)
returns void
language sql as $$
  with o as (
    insert into public.help_offers (request_id, helper_id, note, accepted_at)
    values (pg_temp.rid(p_request), pg_temp.uid(p_helper), p_note, case when p_accepted then now() end)
    returning id
  )
  insert into offer_ids (request, helper, id) select p_request, p_helper, id from o
$$;

create function pg_temp.as_user(p_name text) returns void
language sql as $$
  select set_config(
    'request.jwt.claims',
    format('{"sub":"%s","role":"authenticated"}', (select user_id from ids where name = p_name)),
    true
  )
$$;

-- R and Q ask and hold only `elektryk`, as does W. N1..N14 hold first aid.
select pg_temp.person('R', 'elektryk', 1);
select pg_temp.person('Q', 'elektryk', 1);
select pg_temp.person('W', 'elektryk', 2);
select pg_temp.person('N' || n) from generate_series(1, 14) as n;

select pg_temp.request('q1', 'R', 'Potrzebuję pomocy przy opatrunku po zabiegu', 'Klatka B, sobota 10:00, tel. 600 100 200');
select pg_temp.request('q2', 'R', 'Prośba, którą proszący zamknie po przyjęciu', 'Świetlica, piątek 17:00');
select pg_temp.request('q3', 'R', 'Prośba, którą zgłosi troje sąsiadów', 'Garaż za blokiem, niedziela 12:00');
select pg_temp.request('q4', 'R', 'Prośba, którą ukryje operator serwisu', 'Klub osiedlowy, wtorek 18:00');
select pg_temp.request('q5', 'R', 'Prośba z ofertami, które proszący zgłosi', 'Brama od podwórka, środa 9:00');
select pg_temp.request('q6', 'R', 'Prośba, którą proszący usunie po zgłoszeniu');
select pg_temp.request('x1', 'Q', 'Gniazdko w kuchni iskrzy, proszę o pomoc', null, 'elektryk');

select pg_temp.offer('q1', 'N4');
select pg_temp.offer('q2', 'N2', null, true);
select pg_temp.offer('q3', 'N5', null, true);
select pg_temp.offer('q3', 'N6');
select pg_temp.offer('q4', 'N11', null, true);
select pg_temp.offer('q4', 'N12');
select pg_temp.offer('q5', 'N2', 'Mogę pomóc w sobotę rano');
select pg_temp.offer('q5', 'N3', null, true);
select pg_temp.offer('q5', 'N4');
select pg_temp.offer('q5', 'N5');
select pg_temp.offer('q5', 'N13', 'Mam apteczkę i chwilę czasu');
select pg_temp.offer('q6', 'N8', 'Oferta na prośbie do usunięcia');

with c as (
  insert into public.courses (organiser_id, skill_slug, title, description, duration_minutes)
  values (pg_temp.uid('R'), 'elektryk', 'Kurs ukrywany', 'Kurs, który ukryje operator serwisu', 60)
  returning id
)
insert into course_ids (name, id) select 'k1', id from c;

-- ---------------------------------------------------------------------------
-- Privileges and shape
-- ---------------------------------------------------------------------------

select ok(
  not exists (
    select 1
    from unnest(array[
      'public.operator_list_moderated_content()',
      'public.operator_list_content_reports()',
      'public.operator_list_moderated_courses()',
      'public.operator_hide_content(text, uuid, text, text)',
      'public.operator_restore_content(text, uuid, text)',
      'public.content_decision_check(text, uuid, text)'
    ]) as f(fn)
    cross join unnest(array['anon', 'authenticated']) as r(role)
    where has_function_privilege(r.role, f.fn, 'execute')
  ),
  'operator_not_executable_by_clients: the new list and the replaced operator functions stay closed to clients'
);

select ok(
  (select pg_get_userbyid(p.proowner) = 'postgres' and p.prosecdef
   from pg_proc p where p.oid = 'public.report_content(text, uuid, text, text)'::regprocedure)
    and has_function_privilege('authenticated', 'public.report_content(text, uuid, text, text)', 'execute')
    and not has_function_privilege('anon', 'public.report_content(text, uuid, text, text)', 'execute')
    and (select count(*) from pg_proc p where p.proname = 'report_content') = 1,
  'report_content_unchanged: same owner, definer, grants and signature, and no overload'
);

select ok(
  not exists (
    select 1
    from unnest(array[
      'operator_list_moderated_content',
      'operator_list_content_reports',
      'operator_hide_content',
      'operator_restore_content',
      'content_decision_check'
    ]) as f(name)
    where (
      select count(*) filter (where pg_get_userbyid(p.proowner) = 'postgres' and not p.prosecdef) <> 1 or count(*) <> 1
      from pg_proc p
      where p.proname = f.name and p.pronamespace = 'public'::regnamespace
    )
  ),
  'operator_functions_unchanged: each is a single postgres-owned invoker function'
);

select throws_ok(
  $$
    insert into public.content_reports (reporter_id, subject_id, kind, item_id, reason, item_snapshot)
    values (pg_temp.uid('N1'), pg_temp.uid('R'), 'person', gen_random_uuid(), 'offensive', '{}')
  $$,
  '23514', null::text, 'kind_check: a kind outside the three is refused by the table'
);

select set_eq(
  $$
    select t.name
    from pg_proc p
    cross join lateral unnest(p.proargnames, p.proargmodes) as t(name, mode)
    where p.oid = 'public.get_my_help_requests()'::regprocedure and t.mode = 't'
  $$,
  $$ values ('id'), ('skill_slug'), ('category_slug'), ('description'), ('details'), ('expires_on'),
            ('renewed'), ('is_closed'), ('is_expired'), ('erase_on'), ('hidden_reason'),
            ('moderation_reasons'), ('awaiting_review'), ('waiting_count'), ('accepted_count') $$,
  'requester_sees_no_reporter: get_my_help_requests has no note, reporter or count of reports'
);

-- ---------------------------------------------------------------------------
-- Who may report a request
-- ---------------------------------------------------------------------------

set local role authenticated;

select pg_temp.as_user('N1');
select lives_ok(
  $$ select public.report_content('help_request', pg_temp.rid('q1'), 'offensive', 'Opis obraża sąsiadów') $$,
  'report_visible: a neighbour who sees the request reports it'
);
select pg_temp.as_user('W');
select throws_ok(
  $$ select public.report_content('help_request', pg_temp.rid('q1'), 'offensive', null) $$,
  'P0001', 'report_not_found', 'report_needs_the_skill: a neighbour without the skill does not find it'
);
select pg_temp.as_user('R');
select throws_ok(
  $$ select public.report_content('help_request', pg_temp.rid('q1'), 'offensive', null) $$,
  'P0001', 'report_own', 'report_own: the person asking cannot report their own request'
);
select pg_temp.as_user('N1');
select throws_ok(
  $$ select public.report_content('help_request', gen_random_uuid(), 'offensive', null) $$,
  'P0001', 'report_not_found', 'report_missing: an unknown id'
);
select throws_ok(
  $$ select public.report_content('person', pg_temp.rid('q1'), 'offensive', null) $$,
  'P0001', 'report_kind_invalid', 'validation: unknown kind'
);

select pg_temp.as_user('R');
select public.close_help_request(pg_temp.rid('q2'));
select pg_temp.as_user('N2');
select lives_ok(
  $$ select public.report_content('help_request', pg_temp.rid('q2'), 'unsafe', 'Miejsce spotkania jest niebezpieczne') $$,
  'report_accepted_helper: an accepted helper reports a request that left the neighbours'' list'
);
select pg_temp.as_user('N3');
select throws_ok(
  $$ select public.report_content('help_request', pg_temp.rid('q2'), 'unsafe', null) $$,
  'P0001', 'report_not_found', 'report_accepted_helper: a closed request is not found by a neighbour with no offer'
);
select pg_temp.as_user('N4');
select lives_ok(
  $$ select public.report_content('help_request', pg_temp.rid('q1'), 'misleading', null) $$,
  'report_waiting_helper: a helper whose offer waits may report'
);

-- ---------------------------------------------------------------------------
-- The copy of the text
-- ---------------------------------------------------------------------------

reset role;
select is(
  (select item_snapshot from public.content_reports where item_id = pg_temp.rid('q1') and reporter_id = pg_temp.uid('N1')),
  jsonb_build_object('description', 'Potrzebuję pomocy przy opatrunku po zabiegu'),
  'snapshot: the description only, for a neighbour'
);
select is(
  (select item_snapshot from public.content_reports where item_id = pg_temp.rid('q1') and reporter_id = pg_temp.uid('N4')),
  jsonb_build_object('description', 'Potrzebuję pomocy przy opatrunku po zabiegu'),
  'snapshot: and for a helper who is still waiting'
);
select is(
  (select item_snapshot from public.content_reports where item_id = pg_temp.rid('q2') and reporter_id = pg_temp.uid('N2')),
  jsonb_build_object(
    'description', 'Prośba, którą proszący zamknie po przyjęciu',
    'details', 'Świetlica, piątek 17:00'
  ),
  'snapshot: with the details for an accepted helper'
);
select ok(
  (select subject_id = pg_temp.uid('R') and kind = 'help_request'
   from public.content_reports where item_id = pg_temp.rid('q2')),
  'subject: the report is about the person asking'
);

-- ---------------------------------------------------------------------------
-- Once per text
-- ---------------------------------------------------------------------------

set local role authenticated;
select pg_temp.as_user('N1');
select throws_ok(
  $$ select public.report_content('help_request', pg_temp.rid('q1'), 'unsafe', null) $$,
  'P0001', 'report_already_sent', 'once_per_text: a second report of the same text is refused'
);
select ok(
  (select reported from public.get_nearby_help_requests() where id = pg_temp.rid('q1')),
  'reported_flag: the list marks the request as reported for its reporter'
);
select pg_temp.as_user('N3');
select ok(
  (select not reported from public.get_nearby_help_requests() where id = pg_temp.rid('q1')),
  'reported_flag: and not for another neighbour'
);

-- The description differs by whitespace alone, which normalisation folds.
select pg_temp.as_user('R');
select public.update_help_request(
  pg_temp.rid('q1'),
  '  Potrzebuję pomocy   przy opatrunku po zabiegu ',
  'Klatka B, sobota 10:00, tel. 600 100 200'
);
select pg_temp.as_user('N1');
select throws_ok(
  $$ select public.report_content('help_request', pg_temp.rid('q1'), 'unsafe', null) $$,
  'P0001', 'report_already_sent', 'once_per_text: saving the same text does not reopen reporting'
);

select pg_temp.as_user('R');
select public.update_help_request(
  pg_temp.rid('q1'),
  'Potrzebuję pomocy przy zmianie opatrunku',
  'Klatka B, sobota 10:00, tel. 600 100 200'
);
select pg_temp.as_user('N1');
select ok(
  (select not reported from public.get_nearby_help_requests() where id = pg_temp.rid('q1')),
  'once_per_text: after the description changes the request is no longer marked'
);
select lives_ok(
  $$ select public.report_content('help_request', pg_temp.rid('q1'), 'misleading', null) $$,
  'once_per_text: and the same resident may report the new text'
);
select pg_temp.as_user('N3');
select ok(
  exists (select 1 from public.get_nearby_help_requests() where id = pg_temp.rid('q1')),
  'threshold_counts_residents: three reports from two residents do not hide the request'
);

-- ---------------------------------------------------------------------------
-- Threshold
-- ---------------------------------------------------------------------------

select pg_temp.as_user('N7');
select public.report_content('help_request', pg_temp.rid('q3'), 'offensive', 'Opis wyśmiewa starszych sąsiadów');
select pg_temp.as_user('N8');
select public.report_content('help_request', pg_temp.rid('q3'), 'unsafe', null);

select pg_temp.as_user('N10');
select ok(
  exists (select 1 from public.get_nearby_help_requests() where id = pg_temp.rid('q3')),
  'threshold: after two reports the request is still listed'
);
select pg_temp.as_user('N9');
select lives_ok(
  $$ select public.report_content('help_request', pg_temp.rid('q3'), 'offensive', null) $$,
  'threshold: the third resident reports'
);

select pg_temp.as_user('N10');
select ok(
  not exists (select 1 from public.get_nearby_help_requests() where id = pg_temp.rid('q3')),
  'threshold: the request is gone from the fourth neighbour''s list'
);
select throws_ok(
  $$ select public.offer_help(pg_temp.rid('q3'), null) $$,
  'P0001', 'help_not_found', 'threshold: a new offer is refused'
);
select throws_ok(
  $$ select public.report_content('help_request', pg_temp.rid('q3'), 'offensive', null) $$,
  'P0001', 'report_not_found', 'threshold: a neighbour with no offer cannot report a hidden request'
);

select pg_temp.as_user('R');
select results_eq(
  $$ select hidden_reason, moderation_reasons, awaiting_review from public.get_my_help_requests() where id = pg_temp.rid('q3') $$,
  $$ values ('reports_pending'::text, array['offensive', 'unsafe']::text[], false) $$,
  'threshold: the person asking gets reports_pending with the distinct reasons'
);
select pg_temp.as_user('N5');
select results_eq(
  $$ select state, details, moderation from public.get_my_help_offers() where request_id = pg_temp.rid('q3') $$,
  $$ values ('accepted'::text, 'Garaż za blokiem, niedziela 12:00'::text, 'reports_pending'::text) $$,
  'pending_for_helpers: an accepted helper still reads the details'
);
select pg_temp.as_user('R');
select lives_ok(
  $$ select public.accept_help_offer(pg_temp.oid('q3', 'N6')) $$,
  'pending_for_helpers: an offer that was waiting can still be accepted'
);
select pg_temp.as_user('N6');
select lives_ok(
  $$ select public.report_content('help_request', pg_temp.rid('q3'), 'misleading', null) $$,
  'pending_for_helpers: a helper may report a pending request'
);

reset role;
select is(
  (select item_snapshot ->> 'details' from public.content_reports
   where item_id = pg_temp.rid('q3') and reporter_id = pg_temp.uid('N6')),
  'Garaż za blokiem, niedziela 12:00',
  'snapshot: a helper accepted a moment ago reports with the details'
);
select results_eq(
  $$ select kind, state, operator_reason, edited_since_hidden, undecided_reports, title, description, details
     from public.operator_list_moderated_content() where item_id = pg_temp.rid('q3') $$,
  $$ values ('help_request'::text, 'reports_pending'::text, null::text, false, 4, null::text,
             'Prośba, którą zgłosi troje sąsiadów'::text, 'Garaż za blokiem, niedziela 12:00'::text) $$,
  'moderated_list: the operator finds the pending request with its texts'
);
select results_eq(
  $$ select kind, item_state, changed_since_report, current_title, current_description, current_meeting_details, note
     from public.operator_list_content_reports()
     where item_id = pg_temp.rid('q3') and reporter_id = pg_temp.uid('N7') $$,
  $$ values ('help_request'::text, 'reports_pending'::text, false, null::text,
             'Prośba, którą zgłosi troje sąsiadów'::text, 'Garaż za blokiem, niedziela 12:00'::text,
             'Opis wyśmiewa starszych sąsiadów'::text) $$,
  'reports_list: a report on a request carries the description and the details, and no title'
);
select results_eq(
  $$ select item_state, changed_since_report, current_description
     from public.operator_list_content_reports()
     where item_id = pg_temp.rid('q1') and reporter_id = pg_temp.uid('N1')
     order by created_at limit 1 $$,
  $$ values ('visible'::text, true, 'Potrzebuję pomocy przy zmianie opatrunku'::text) $$,
  'reports_list: a report shows the request as it is now and that its text changed since'
);

-- ---------------------------------------------------------------------------
-- Operator hide and restore of a request
-- ---------------------------------------------------------------------------

set local role authenticated;
select pg_temp.as_user('N1');
select public.report_content('help_request', pg_temp.rid('q4'), 'personal_data', 'W opisie jest adres sąsiada');

reset role;
select is(
  public.operator_hide_content('help_request', pg_temp.rid('q4'), 'personal_data', 'W opisie jest prywatny adres'),
  'hidden',
  'operator_hide: the operator hides the request'
);
select ok(
  (select decision = 'upheld' and decided_at is not null from public.content_reports where item_id = pg_temp.rid('q4')),
  'operator_hide: its undecided report is upheld'
);

set local role authenticated;
select pg_temp.as_user('N10');
select ok(
  not exists (select 1 from public.get_nearby_help_requests() where id = pg_temp.rid('q4')),
  'operator_hide: the request is hidden from neighbours'
);
select pg_temp.as_user('N11');
select results_eq(
  $$ select state, details, details_until, moderation from public.get_my_help_offers() where request_id = pg_temp.rid('q4') $$,
  $$ values ('accepted'::text, null::text, null::date, 'operator_hidden'::text) $$,
  'operator_hide: an accepted helper loses the details'
);
select throws_ok(
  $$ select public.report_content('help_request', pg_temp.rid('q4'), 'personal_data', null) $$,
  'P0001', 'report_not_found', 'operator_hide: a decided request cannot be reported, even by an accepted helper'
);
select pg_temp.as_user('R');
select throws_ok(
  $$ select public.accept_help_offer(pg_temp.oid('q4', 'N12')) $$,
  'P0001', 'help_not_open', 'operator_hide: accepting is refused'
);
select results_eq(
  $$ select hidden_reason, moderation_reasons, awaiting_review from public.get_my_help_requests() where id = pg_temp.rid('q4') $$,
  $$ values ('operator_hidden'::text, array['personal_data']::text[], false) $$,
  'operator_hide: the person asking gets operator_hidden and the operator''s reason'
);

select public.update_help_request(pg_temp.rid('q4'), 'Poprawiona prośba bez adresu sąsiada', 'Klub osiedlowy, wtorek 18:00');
select results_eq(
  $$ select hidden_reason, awaiting_review from public.get_my_help_requests() where id = pg_temp.rid('q4') $$,
  $$ values ('operator_hidden'::text, true) $$,
  'operator_hide: an edit marks the request as corrected and does not restore it'
);

reset role;
select results_eq(
  $$ select kind, state, operator_reason, edited_since_hidden, undecided_reports
     from public.operator_list_moderated_content() where item_id = pg_temp.rid('q4') $$,
  $$ values ('help_request'::text, 'operator_hidden'::text, 'personal_data'::text, true, 0) $$,
  'operator_hide: the operator sees the request as corrected'
);
select is(
  public.operator_restore_content('help_request', pg_temp.rid('q4'), 'Adres usunięty z opisu'),
  'restored',
  'operator_restore: the operator restores the corrected request'
);

set local role authenticated;
select pg_temp.as_user('N10');
select ok(
  exists (select 1 from public.get_nearby_help_requests() where id = pg_temp.rid('q4')),
  'operator_restore: the request is listed again'
);
select pg_temp.as_user('N11');
select results_eq(
  $$ select details, moderation from public.get_my_help_offers() where request_id = pg_temp.rid('q4') $$,
  $$ values ('Klub osiedlowy, wtorek 18:00'::text, null::text) $$,
  'operator_restore: the accepted helper reads the details again'
);

select pg_temp.as_user('N7');
select public.report_content('help_request', pg_temp.rid('q4'), 'offensive', null);
select pg_temp.as_user('N8');
select public.report_content('help_request', pg_temp.rid('q4'), 'offensive', null);
select pg_temp.as_user('N9');
select public.report_content('help_request', pg_temp.rid('q4'), 'offensive', null);

select pg_temp.as_user('N10');
select ok(
  exists (select 1 from public.get_nearby_help_requests() where id = pg_temp.rid('q4')),
  'protected: three new reporters do not hide a restored request'
);

-- The person asking changes the text. Undecided reports count whatever text they were about, so
-- the next report reaches the threshold.
select pg_temp.as_user('R');
select public.update_help_request(pg_temp.rid('q4'), 'Prośba zmieniona po decyzji operatora', 'Klub osiedlowy, wtorek 18:00');
select pg_temp.as_user('N10');
select public.report_content('help_request', pg_temp.rid('q4'), 'offensive', null);

select pg_temp.as_user('N14');
select ok(
  not exists (select 1 from public.get_nearby_help_requests() where id = pg_temp.rid('q4')),
  'protected: after the text changes, reports hide the request again'
);
select pg_temp.as_user('R');
select is(
  (select hidden_reason from public.get_my_help_requests() where id = pg_temp.rid('q4')),
  'reports_pending',
  'protected: and the person asking is told so'
);

-- ---------------------------------------------------------------------------
-- Reporting an offer
-- ---------------------------------------------------------------------------

-- R's first report of the day is of the other kind: the limit below counts both.
select lives_ok(
  $$ select public.report_content('help_request', pg_temp.rid('x1'), 'misleading', null) $$,
  'report_visible: a resident who asks for help reports a neighbour''s request like anyone else'
);

select pg_temp.as_user('N1');
select throws_ok(
  $$ select public.report_content('help_offer', pg_temp.oid('q5', 'N2'), 'offensive', null) $$,
  'P0001', 'report_not_found', 'offer_only_requester: another resident does not find the offer'
);
select pg_temp.as_user('N2');
select throws_ok(
  $$ select public.report_content('help_offer', pg_temp.oid('q5', 'N2'), 'offensive', null) $$,
  'P0001', 'report_not_found', 'offer_only_requester: nor does the helper who made it'
);
select pg_temp.as_user('R');
select throws_ok(
  $$ select public.report_content('help_offer', gen_random_uuid(), 'offensive', null) $$,
  'P0001', 'report_not_found', 'offer_missing: an unknown id'
);
select throws_ok(
  $$ select public.report_content('help_offer', pg_temp.rid('q5'), 'offensive', null) $$,
  'P0001', 'report_not_found', 'offer_missing: a request id is not an offer id'
);

select lives_ok(
  $$ select public.report_content('help_offer', pg_temp.oid('q5', 'N2'), 'offensive', 'Notatka obraża proszącego') $$,
  'report_offer: the person asking reports a waiting offer'
);
select is_empty(
  $$ select 1 from public.get_my_help_request_offers() where offer_id = pg_temp.oid('q5', 'N2') $$,
  'report_offer: it leaves the list of the person asking'
);
select throws_ok(
  $$ select public.report_content('help_offer', pg_temp.oid('q5', 'N2'), 'unsafe', null) $$,
  'P0001', 'report_already_sent', 'report_offer: an offer is reported once'
);
select pg_temp.as_user('N2');
select results_eq(
  $$ select state, removed_reason from public.get_my_help_offers() where request_id = pg_temp.rid('q5') $$,
  $$ values ('dismissed'::text, null::text) $$,
  'report_offer: the helper reads that the offer was not taken, and nothing about a report'
);

select pg_temp.as_user('R');
select lives_ok(
  $$ select public.report_content('help_offer', pg_temp.oid('q5', 'N3'), 'unsafe', null) $$,
  'report_offer: the person asking reports an accepted offer'
);
select pg_temp.as_user('N3');
select results_eq(
  $$ select state, details from public.get_my_help_offers() where request_id = pg_temp.rid('q5') $$,
  $$ values ('dismissed'::text, null::text) $$,
  'report_offer: the accepted helper stops reading the details'
);

select pg_temp.as_user('R');
select results_eq(
  $$ select hidden_reason, moderation_reasons, awaiting_review from public.get_my_help_requests() where id = pg_temp.rid('q5') $$,
  $$ values (null::text, null::text[], false) $$,
  'offer_no_threshold: reports on its offers put no moderation state on the request'
);

reset role;
select results_eq(
  $$ select kind, item_snapshot, subject_id = pg_temp.uid('N2'), reporter_id = pg_temp.uid('R')
     from public.content_reports where item_id = pg_temp.oid('q5', 'N2') $$,
  $$ values ('help_offer'::text,
             jsonb_build_object('note', 'Mogę pomóc w sobotę rano', 'description', 'Prośba z ofertami, które proszący zgłosi'),
             true, true) $$,
  'snapshot: an offer''s report holds the note and the request''s description, and is about the helper'
);
select is(
  (select item_snapshot from public.content_reports where item_id = pg_temp.oid('q5', 'N3')),
  jsonb_build_object('note', null, 'description', 'Prośba z ofertami, które proszący zgłosi'),
  'snapshot: an offer with no note keeps a null note'
);
select results_eq(
  $$ select kind, item_state, changed_since_report, current_title, current_description, current_meeting_details
     from public.operator_list_content_reports() where item_id = pg_temp.oid('q5', 'N2') $$,
  $$ values ('help_offer'::text, 'visible'::text, false, null::text, 'Mogę pomóc w sobotę rano'::text, null::text) $$,
  'reports_list: a report on an offer carries the note as the description'
);
select ok(
  (select count(*) = 0 from public.operator_list_moderated_content() where kind = 'help_offer')
    and (select reports_hidden_at is null and operator_hidden_at is null from public.help_requests where id = pg_temp.rid('q5')),
  'offer_no_threshold: a reported offer is not under moderation until the operator removes it'
);

-- The report outlives the offer: R deletes the request, and the offer goes with it.
set local role authenticated;
select pg_temp.as_user('R');
select public.report_content('help_offer', pg_temp.oid('q6', 'N8'), 'other', 'Oferta nie dotyczy prośby');
select public.delete_help_request(pg_temp.rid('q6'));
select public.delete_help_request(pg_temp.rid('q2'));

reset role;
select results_eq(
  $$ select kind, item_state, item_snapshot ->> 'note', item_snapshot ->> 'details'
     from public.operator_list_content_reports()
     where item_id in (pg_temp.oid('q6', 'N8'), pg_temp.rid('q2')) order by kind $$,
  $$ values ('help_offer'::text, 'deleted'::text, 'Oferta na prośbie do usunięcia'::text, null::text),
            ('help_request'::text, 'deleted'::text, null::text, 'Świetlica, piątek 17:00'::text) $$,
  'snapshot: reports survive the deletion of the request and of its offers'
);
select is(
  public.operator_restore_content('help_offer', pg_temp.oid('q6', 'N8'), 'Oferta usunięta, zgłoszenie bezzasadne'),
  'item_deleted',
  'item_deleted: restoring a deleted offer answers item_deleted'
);
select is(
  public.operator_hide_content('help_request', pg_temp.rid('q2'), 'unsafe', 'Prośba usunięta, zgłoszenie zasadne'),
  'item_deleted',
  'item_deleted: hiding a deleted request answers item_deleted'
);
select ok(
  (select decision = 'dismissed' from public.content_reports where item_id = pg_temp.oid('q6', 'N8'))
    and (select decision = 'upheld' from public.content_reports where item_id = pg_temp.rid('q2')),
  'item_deleted: their reports are decided all the same'
);

-- Five reports per 24 hours, whatever the kind: R has sent one on a request and three on offers.
set local role authenticated;
select pg_temp.as_user('R');
select lives_ok(
  $$ select public.report_content('help_offer', pg_temp.oid('q5', 'N4'), 'misleading', null) $$,
  'rate_limit: the fifth report within 24 hours passes'
);
select throws_ok(
  $$ select public.report_content('help_offer', pg_temp.oid('q5', 'N5'), 'misleading', null) $$,
  'P0001', 'report_rate_limited', 'rate_limit: the sixth is refused, reports on requests and on offers counted together'
);
select is(
  (select state from public.get_my_help_request_offers() where offer_id = pg_temp.oid('q5', 'N5')),
  'waiting',
  'rate_limit: the refused report did not dismiss the offer'
);

-- ---------------------------------------------------------------------------
-- Operator removal and restore of an offer
-- ---------------------------------------------------------------------------

reset role;
select is(
  public.operator_hide_content('help_offer', pg_temp.oid('q5', 'N2'), 'offensive', 'Notatka obraźliwa wobec proszącego'),
  'hidden',
  'operator_remove: the operator removes the reported offer'
);
select ok(
  (select decision = 'upheld' and decided_at is not null from public.content_reports where item_id = pg_temp.oid('q5', 'N2')),
  'operator_remove: its report is upheld'
);
select results_eq(
  $$ select kind, state, operator_reason, edited_since_hidden, undecided_reports, title, description, details
     from public.operator_list_moderated_content() where item_id = pg_temp.oid('q5', 'N2') $$,
  $$ values ('help_offer'::text, 'removed'::text, 'offensive'::text, false, 0, null::text,
             'Mogę pomóc w sobotę rano'::text, null::text) $$,
  'moderated_list: a removed offer is listed with its note'
);
select is(
  (select item_state from public.operator_list_content_reports() where item_id = pg_temp.oid('q5', 'N2')),
  'removed',
  'reports_list: the report shows the offer as removed'
);

set local role authenticated;
select pg_temp.as_user('N2');
select results_eq(
  $$ select state, removed_reason, details from public.get_my_help_offers() where request_id = pg_temp.rid('q5') $$,
  $$ values ('removed'::text, 'offensive'::text, null::text) $$,
  'operator_remove: the helper reads removed, with the operator''s reason'
);
select throws_ok(
  $$ select public.offer_help(pg_temp.rid('q5'), 'Spróbuję jeszcze raz') $$,
  'P0001', 'help_offer_closed', 'operator_remove: a new offer by that helper on that request is refused'
);

reset role;
select is(
  public.operator_restore_content('help_offer', pg_temp.oid('q5', 'N2'), 'Notatka jednak zgodna z zasadami'),
  'restored',
  'operator_restore: the operator restores the offer'
);
select ok(
  (select operator_removed_at is null and operator_removed_reason is null and dismissed_at is not null
   from public.help_offers where id = pg_temp.oid('q5', 'N2')),
  'operator_restore: the removal is cleared and the dismissal stays'
);
set local role authenticated;
select results_eq(
  $$ select state, removed_reason from public.get_my_help_offers() where request_id = pg_temp.rid('q5') $$,
  $$ values ('dismissed'::text, null::text) $$,
  'operator_restore: the helper reads dismissed again'
);

-- With no report at all: the operator removes an offer and puts it back as it was.
reset role;
select is(
  public.operator_hide_content('help_offer', pg_temp.oid('q5', 'N13'), 'paid_or_advert', 'Notatka reklamuje płatną usługę'),
  'hidden',
  'operator_remove: an offer nobody reported can be removed'
);
set local role authenticated;
select pg_temp.as_user('R');
select is_empty(
  $$ select 1 from public.get_my_help_request_offers() where offer_id = pg_temp.oid('q5', 'N13') $$,
  'operator_remove: it leaves the list of the person asking'
);
reset role;
select is(
  public.operator_restore_content('help_offer', pg_temp.oid('q5', 'N13'), 'Pomyłka operatora'),
  'restored',
  'operator_restore: and restored'
);
set local role authenticated;
select results_eq(
  $$ select state, note from public.get_my_help_request_offers() where offer_id = pg_temp.oid('q5', 'N13') $$,
  $$ values ('waiting'::text, 'Mam apteczkę i chwilę czasu'::text) $$,
  'operator_restore: an offer that was never dismissed is waiting again'
);

reset role;
select is(
  public.operator_restore_content('help_offer', pg_temp.oid('q5', 'N13'), 'Nic do zrobienia'),
  'nothing_to_decide',
  'nothing_to_decide: restoring an offer that is not removed and has no report'
);
select is(
  public.operator_hide_content('help_offer', gen_random_uuid(), 'offensive', 'Pomyłka w identyfikatorze'),
  'nothing_to_decide',
  'nothing_to_decide: removing an id that never existed'
);
select is(
  public.operator_restore_content('help_request', pg_temp.rid('q5'), 'Nic do zrobienia'),
  'nothing_to_decide',
  'nothing_to_decide: restoring a visible request with no report'
);
select throws_ok(
  $$ select public.operator_hide_content('person', pg_temp.rid('q5'), 'offensive', 'Notatka operatora') $$,
  'P0001', 'report_kind_invalid', 'operator_hide: the kind must be one of the three'
);
select throws_ok(
  $$ select public.operator_restore_content('help_offer', pg_temp.oid('q5', 'N13'), '  ') $$,
  'P0001', 'note_required', 'operator_restore: a note is required for every kind'
);

-- ---------------------------------------------------------------------------
-- Both lists across kinds
-- ---------------------------------------------------------------------------

select is(
  public.operator_hide_content('course', (select id from course_ids where name = 'k1'), 'misleading', 'To nie jest kurs'),
  'hidden',
  'course_branch: the operator still hides a course'
);
select set_eq(
  $$ select kind, item_id, state from public.operator_list_moderated_content() $$,
  $$ values ('course'::text, (select id from course_ids where name = 'k1'), 'operator_hidden'::text),
            ('help_request'::text, pg_temp.rid('q3'), 'reports_pending'::text),
            ('help_request'::text, pg_temp.rid('q4'), 'reports_pending'::text) $$,
  'moderated_list: courses and requests under moderation in one list, and no restored offer'
);
select results_eq(
  $$ select kind, item_id from public.operator_list_moderated_courses() $$,
  $$ values ('course'::text, (select id from course_ids where name = 'k1')) $$,
  'moderated_courses: the older list still shows courses only'
);
select results_eq(
  $$ select kind, count(*) from public.operator_list_content_reports() group by kind order by kind $$,
  $$ values ('help_offer'::text, 4::bigint), ('help_request'::text, 14::bigint) $$,
  'reports_list: every report of both kinds is listed'
);
select ok(
  (select bool_and(decision is null) from (select decision from public.operator_list_content_reports() limit 5) as first_rows)
    and (select count(*) from public.operator_list_content_reports() where decision is not null) > 0,
  'reports_list: undecided reports come first'
);

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

select results_eq(
  $$ select kind, action, count(*) from public.content_moderation_events group by kind, action order by kind, action $$,
  $$ values ('course'::text, 'hide'::text, 1::bigint),
            ('help_offer'::text, 'hide'::text, 2::bigint),
            ('help_offer'::text, 'restore'::text, 3::bigint),
            ('help_request'::text, 'hide'::text, 2::bigint),
            ('help_request'::text, 'restore'::text, 1::bigint) $$,
  'events: one row per decision with its kind, none for nothing_to_decide'
);
select ok(
  (select bool_and(reason is not null) from public.content_moderation_events where action = 'hide')
    and (select bool_and(reason is null) from public.content_moderation_events where action = 'restore'),
  'events: a hide carries its reason, a restore none'
);
select set_eq(
  $$ select column_name::text from information_schema.columns
     where table_schema = 'public' and table_name = 'content_moderation_events' $$,
  $$ values ('id'), ('kind'), ('item_id'), ('action'), ('reason'), ('note'), ('occurred_at') $$,
  'events_hold_no_account: the history still has no reporter, author or operator account column'
);
select ok(
  not exists (
    select 1 from public.content_moderation_events e
    join ids i on i.user_id = e.item_id
  ),
  'events_hold_no_account: an offer''s event is keyed by the offer id, never by an account id'
);

select * from finish();
rollback;
