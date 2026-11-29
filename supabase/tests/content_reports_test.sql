-- Content report guarantees (roadmap S-23): no client privileges on the tables, the operator
-- functions or the helpers; the report rules (who may report, once per text, five per 24 hours);
-- the threshold of three residents and the pending state that outlives its reports; the operator's
-- hide and restore, the protection after a restore, and what the organiser and people signed up
-- then read; the copy of the text that outlives the course; the history with no account id; the
-- 90-day purge; and the open-course limit under moderation.
-- Run with `npm run test:db`. Everything is rolled back at the end.

begin;
create extension if not exists pgtap with schema extensions;

select plan(86);

-- ---------------------------------------------------------------------------
-- Fixtures (as postgres)
-- ---------------------------------------------------------------------------

delete from public.profiles;
delete from public.content_moderation_events;
delete from public.skills_density_cells;
delete from public.skills_density_refreshes;
update public.skills_density_config set noise_amplitude = 0;

-- The 2 km square (EPSG:2180) of central Kraków. Fixture squares are offsets (dx, dy) from it.
create temp table base as
select
  floor(extensions.st_x(g) / 2000)::integer as sx,
  floor(extensions.st_y(g) / 2000)::integer as sy
from (
  select extensions.st_transform(extensions.st_setsrid(extensions.st_makepoint(19.9366, 50.0614), 4326), 2180) as g
) as k;

create temp table ids (name text primary key, user_id uuid not null);
create temp table course_ids (name text primary key, id uuid not null);
grant select on ids to authenticated;
grant select, insert on course_ids to authenticated;

-- Adds an eligible resident with one skill in square (dx, dy): 30 days old, confirmed, consented,
-- located before tracking began.
create function pg_temp.person(p_name text, p_dx integer, p_dy integer) returns uuid
language plpgsql as $$
declare
  v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email, created_at, email_confirmed_at)
  values (v_id, v_id || '@reports.test.local', now() - interval '30 days', now() - interval '30 days');

  insert into public.consent_events (user_id, version, source) values (v_id, '2026-10-06', 'signup');

  insert into public.profiles (user_id, location_source, location)
  select
    v_id,
    'pin',
    extensions.st_transform(
      extensions.st_setsrid(
        extensions.st_makepoint((b.sx + p_dx) * 2000 + 250, (b.sy + p_dy) * 2000 + 250),
        2180
      ),
      4326
    )::extensions.geography
  from base b;

  insert into public.profile_skills (user_id, skill_slug, level) values (v_id, 'pierwsza-pomoc', 2);
  insert into ids (name, user_id) values (p_name, v_id);

  return v_id;
end;
$$;

-- Adds an open course of A, past create_course and its limit of three.
create function pg_temp.course(p_name text, p_title text, p_description text, p_meeting text default null)
returns void
language sql as $$
  with c as (
    insert into public.courses (organiser_id, skill_slug, title, description, duration_minutes, meeting_details)
    select user_id, 'pierwsza-pomoc', p_title, p_description, 60, p_meeting from ids where name = 'A'
    returning id
  )
  insert into course_ids (name, id) select p_name, id from c
$$;

create function pg_temp.uid(p_name text) returns uuid
language sql as $$
  select user_id from ids where name = p_name
$$;

create function pg_temp.cid(p_name text) returns uuid
language sql as $$
  select id from course_ids where name = p_name
$$;

create function pg_temp.as_user(p_name text) returns void
language sql as $$
  select set_config(
    'request.jwt.claims',
    format('{"sub":"%s","role":"authenticated"}', (select user_id from ids where name = p_name)),
    true
  )
$$;

-- Square (0, 0): A and O organise; P1..P19 are neighbours, so the square is far above k = 5.
-- Square (2, 0), two squares away: C.
select pg_temp.person('A', 0, 0);
select pg_temp.person('O', 0, 0);
select pg_temp.person('P' || n, 0, 0) from generate_series(1, 19) as n;
select pg_temp.person('C', 2, 0);

select pg_temp.course('c1', 'Kurs pierwszej pomocy', 'Podstawy pierwszej pomocy dla sąsiadów');
select pg_temp.course('c2', 'Kurs zamknięty', 'Kurs, który organizator zamknął po zapisach', 'Świetlica, piątek 17:00');
select pg_temp.course('c3', 'Kurs zgłaszany', 'Kurs, który zgłosi troje sąsiadów', 'Świetlica, sobota 10:00');
select pg_temp.course('c4', 'Kurs ukrywany', 'Kurs, który ukryje operator serwisu', 'Garaż za blokiem, niedziela 12:00');
select pg_temp.course('c5', 'Kurs z kopią', 'Pierwotny opis kursu przed zmianą', 'Klub osiedlowy, wtorek 18:00');
select pg_temp.course('c6', 'Kurs usuwany', 'Kurs, który organizator usunie po zgłoszeniu');
select pg_temp.course('c7', 'Kurs spokojny', 'Kurs, którego nikt nie zgłosił na początku');
select pg_temp.course('r' || n, 'Kurs limitu ' || n, 'Kurs numer ' || n || ' do limitu zgłoszeń') from generate_series(1, 6) as n;

insert into public.course_signups (course_id, user_id) values
  (pg_temp.cid('c2'), pg_temp.uid('P2')),
  (pg_temp.cid('c4'), pg_temp.uid('P15')),
  (pg_temp.cid('c5'), pg_temp.uid('P17'));
update public.courses set is_open = false where id = pg_temp.cid('c2');

-- ---------------------------------------------------------------------------
-- Privileges and shape
-- ---------------------------------------------------------------------------

select ok(
  not exists (
    select 1
    from unnest(array['anon', 'authenticated']) as r(role)
    cross join unnest(array['public.content_reports', 'public.content_moderation_events']) as t(tbl)
    cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) as p(priv)
    where has_table_privilege(r.role, t.tbl, p.priv)
  ),
  'no_client_table_privileges: anon and authenticated hold nothing on reports or moderation events'
);

select ok(
  (select relrowsecurity from pg_class where oid = 'public.content_reports'::regclass)
    and (select relrowsecurity from pg_class where oid = 'public.content_moderation_events'::regclass),
  'rls: both tables have RLS enabled'
);

select ok(
  has_function_privilege('authenticated', 'public.report_content(text, uuid, text, text)', 'execute')
    and not has_function_privilege('anon', 'public.report_content(text, uuid, text, text)', 'execute'),
  'report_authenticated_only: report_content executes for authenticated and never for anon'
);

select ok(
  not exists (
    select 1
    from unnest(array[
      'public.operator_list_content_reports()',
      'public.operator_list_moderated_courses()',
      'public.operator_hide_content(text, uuid, text, text)',
      'public.operator_restore_content(text, uuid, text)',
      'public.content_decision_check(text, uuid, text)',
      'public.content_reported_by(text, uuid, uuid, timestamptz)',
      'public.purge_content_reports()'
    ]) as f(fn)
    cross join unnest(array['anon', 'authenticated']) as r(role)
    where has_function_privilege(r.role, f.fn, 'execute')
  ),
  'operator_and_helpers_not_executable_by_clients: no client can read reports, decide or call a helper'
);

select ok(
  not exists (
    select 1
    from unnest(array[
      'public.get_my_courses()',
      'public.get_nearby_courses()',
      'public.get_my_course_signups()',
      'public.report_content(text, uuid, text, text)'
    ]) as f(fn)
    join pg_proc p on p.oid = f.fn::regprocedure
    where pg_get_userbyid(p.proowner) <> 'postgres'
       or not p.prosecdef
       or has_function_privilege('anon', f.fn, 'execute')
       or not has_function_privilege('authenticated', f.fn, 'execute')
  ),
  'recreated_keep_owner_and_grants: the recreated lists are definer, owned by postgres, for authenticated only'
);

select set_eq(
  $$
    select t.name
    from pg_proc p
    cross join lateral unnest(p.proargnames, p.proargmodes) as t(name, mode)
    where p.oid = 'public.get_my_courses()'::regprocedure and t.mode = 't'
  $$,
  $$ values ('id'), ('skill_slug'), ('title'), ('description'), ('duration_minutes'), ('capacity'),
            ('meeting_details'), ('is_open'), ('expires_on'), ('signup_count'), ('hidden_reason'),
            ('is_expired'), ('moderation_reasons'), ('awaiting_review') $$,
  'organiser_sees_no_reporter: get_my_courses has no note, reporter or count of reports'
);

select set_eq(
  $$ select column_name::text from information_schema.columns
     where table_schema = 'public' and table_name = 'content_moderation_events' $$,
  $$ values ('id'), ('kind'), ('item_id'), ('action'), ('reason'), ('note'), ('occurred_at') $$,
  'events_hold_no_account: the history has no reporter, author or operator account column'
);

-- ---------------------------------------------------------------------------
-- Validation
-- ---------------------------------------------------------------------------

set local role authenticated;

select set_config('request.jwt.claims', '{"role":"authenticated"}', true);
select throws_ok(
  $$ select public.report_content('course', pg_temp.cid('c1'), 'offensive', null) $$,
  'P0001', 'not_authenticated', 'not_authenticated: a token without a user is refused'
);

select pg_temp.as_user('P1');
select throws_ok(
  $$ select public.report_content('help_request', pg_temp.cid('c1'), 'offensive', null) $$,
  'P0001', 'report_kind_invalid', 'validation: unknown kind'
);
select throws_ok(
  $$ select public.report_content('course', pg_temp.cid('c1'), 'boring', null) $$,
  'P0001', 'report_reason_invalid', 'validation: unknown reason'
);
select throws_ok(
  $$ select public.report_content('course', pg_temp.cid('c1'), 'offensive', repeat('a', 301)) $$,
  'P0001', 'report_note_invalid', 'validation: a note over 300 characters'
);
select throws_ok(
  $$ select public.report_content('course', pg_temp.cid('c1'), 'offensive', 'Zadzwoń do mnie 600 100 200') $$,
  'P0001', 'report_note_contact', 'validation: a note with a phone number'
);
select throws_ok(
  $$ select public.report_content('course', pg_temp.cid('c1'), 'other', '   ') $$,
  'P0001', 'report_note_required', 'validation: the reason other needs a note'
);

-- ---------------------------------------------------------------------------
-- Who may report
-- ---------------------------------------------------------------------------

select lives_ok(
  $$ select public.report_content('course', pg_temp.cid('c1'), 'offensive', 'Opis obraża sąsiadów') $$,
  'report_visible: a neighbour who sees the course reports it'
);

select pg_temp.as_user('C');
select throws_ok(
  $$ select public.report_content('course', pg_temp.cid('c1'), 'offensive', null) $$,
  'P0001', 'report_not_found', 'report_not_visible_is_not_found: two squares away'
);
select pg_temp.as_user('A');
select throws_ok(
  $$ select public.report_content('course', pg_temp.cid('c1'), 'offensive', null) $$,
  'P0001', 'report_own', 'report_own: the organiser cannot report their own course'
);
select pg_temp.as_user('P1');
select throws_ok(
  $$ select public.report_content('course', gen_random_uuid(), 'offensive', null) $$,
  'P0001', 'report_not_found', 'report_missing: an unknown id'
);

select pg_temp.as_user('P2');
select lives_ok(
  $$ select public.report_content('course', pg_temp.cid('c2'), 'unsafe', null) $$,
  'report_signed_up: a resident signed up to a closed course reports it'
);
select pg_temp.as_user('P3');
select throws_ok(
  $$ select public.report_content('course', pg_temp.cid('c2'), 'unsafe', null) $$,
  'P0001', 'report_not_found', 'report_signed_up: a closed course is not found by a neighbour who is not signed up'
);

-- ---------------------------------------------------------------------------
-- Once per text
-- ---------------------------------------------------------------------------

select pg_temp.as_user('P1');
select throws_ok(
  $$ select public.report_content('course', pg_temp.cid('c1'), 'unsafe', null) $$,
  'P0001', 'report_already_sent', 'once_per_text: a second report of the same text is refused'
);
select ok(
  (select reported from public.get_nearby_courses() where id = pg_temp.cid('c1')),
  'reported_flag: the list marks the course as reported for its reporter'
);
select pg_temp.as_user('P4');
select ok(
  (select not reported from public.get_nearby_courses() where id = pg_temp.cid('c1')),
  'reported_flag: and not for another neighbour'
);

-- Only the capacity changes; the title differs by whitespace alone, which normalisation folds.
select pg_temp.as_user('A');
select public.update_course(pg_temp.cid('c1'), '  Kurs pierwszej   pomocy ', 'Podstawy pierwszej pomocy dla sąsiadów', 60, 12, null);
select pg_temp.as_user('P1');
select throws_ok(
  $$ select public.report_content('course', pg_temp.cid('c1'), 'unsafe', null) $$,
  'P0001', 'report_already_sent', 'once_per_text: a new capacity does not reopen reporting'
);

select pg_temp.as_user('A');
select public.update_course(pg_temp.cid('c1'), 'Kurs pierwszej pomocy', 'Zmieniony opis kursu pierwszej pomocy', 60, 12, null);
select pg_temp.as_user('P1');
select ok(
  (select not reported from public.get_nearby_courses() where id = pg_temp.cid('c1')),
  'once_per_text: after the organiser changes the description the course is no longer marked'
);
select lives_ok(
  $$ select public.report_content('course', pg_temp.cid('c1'), 'misleading', null) $$,
  'once_per_text: and the same resident may report the new text'
);

select pg_temp.as_user('P4');
select public.report_content('course', pg_temp.cid('c1'), 'offensive', null);
select pg_temp.as_user('P3');
select ok(
  exists (select 1 from public.get_nearby_courses() where id = pg_temp.cid('c1')),
  'threshold_counts_residents: three reports from two residents do not hide the course'
);

-- ---------------------------------------------------------------------------
-- Daily limit
-- ---------------------------------------------------------------------------

select pg_temp.as_user('P5');
select lives_ok(
  $$ select public.report_content('course', id, 'misleading', null)
     from course_ids where name in ('r1', 'r2', 'r3', 'r4', 'r5') $$,
  'rate_limit: five reports within 24 hours pass'
);
select throws_ok(
  $$ select public.report_content('course', pg_temp.cid('r6'), 'misleading', null) $$,
  'P0001', 'report_rate_limited', 'rate_limit: the sixth within 24 hours is refused'
);

reset role;
update public.content_reports set created_at = now() - interval '25 hours'
where reporter_id = pg_temp.uid('P5') and item_id = pg_temp.cid('r1');
set local role authenticated;
select pg_temp.as_user('P5');
select lives_ok(
  $$ select public.report_content('course', pg_temp.cid('r6'), 'misleading', null) $$,
  'rate_limit: a report older than 24 hours does not count'
);

-- ---------------------------------------------------------------------------
-- Threshold
-- ---------------------------------------------------------------------------

select pg_temp.as_user('P6');
select public.report_content('course', pg_temp.cid('c3'), 'offensive', 'Tytuł wyśmiewa starszych sąsiadów');
select pg_temp.as_user('P7');
select public.report_content('course', pg_temp.cid('c3'), 'unsafe', null);

select pg_temp.as_user('P9');
select ok(
  exists (select 1 from public.get_nearby_courses() where id = pg_temp.cid('c3')),
  'threshold: after two reports the course is still listed'
);
select pg_temp.as_user('P10');
select lives_ok(
  $$ select public.sign_up_for_course(pg_temp.cid('c3')) $$,
  'threshold: and can still be signed up for'
);

select pg_temp.as_user('P8');
select lives_ok(
  $$ select public.report_content('course', pg_temp.cid('c3'), 'offensive', null) $$,
  'threshold: the third resident reports'
);

select pg_temp.as_user('P9');
select ok(
  not exists (select 1 from public.get_nearby_courses() where id = pg_temp.cid('c3')),
  'threshold: the course is gone from the fourth neighbour''s list'
);
select pg_temp.as_user('P11');
select throws_ok(
  $$ select public.sign_up_for_course(pg_temp.cid('c3')) $$,
  'P0001', 'course_not_found', 'threshold: a sign-up is refused'
);
select throws_ok(
  $$ select public.report_content('course', pg_temp.cid('c3'), 'offensive', null) $$,
  'P0001', 'report_not_found', 'threshold: a neighbour who is not signed up cannot report a hidden course'
);

select pg_temp.as_user('A');
select results_eq(
  $$ select hidden_reason, moderation_reasons, awaiting_review from public.get_my_courses() where id = pg_temp.cid('c3') $$,
  $$ values ('reports_pending'::text, array['offensive', 'unsafe']::text[], false) $$,
  'threshold: the organiser gets reports_pending with the distinct reasons'
);

select pg_temp.as_user('P10');
select results_eq(
  $$ select meeting_details, moderation, available, reported from public.get_my_course_signups() where id = pg_temp.cid('c3') $$,
  $$ values ('Świetlica, sobota 10:00'::text, 'reports_pending'::text, false, false) $$,
  'pending_for_signups: the meeting details stay and the stage is reports_pending'
);
select lives_ok(
  $$ select public.report_content('course', pg_temp.cid('c3'), 'misleading', null) $$,
  'pending_for_signups: a resident signed up may report a pending course'
);

-- The state holds: two of the reporters unregister, their reports cascade away, nothing is decided.
reset role;
delete from auth.users where id in (pg_temp.uid('P6'), pg_temp.uid('P7'));

select is(
  (select count(distinct reporter_id) from public.content_reports where item_id = pg_temp.cid('c3')),
  2::bigint,
  'state_holds: the reports of residents who unregistered are gone'
);
select results_eq(
  $$ select state, undecided_reports, active_signups, operator_reason
     from public.operator_list_moderated_courses() where item_id = pg_temp.cid('c3') $$,
  $$ values ('reports_pending'::text, 2, 1, null::text) $$,
  'state_holds: the operator still finds the course among the moderated ones'
);

set local role authenticated;
select pg_temp.as_user('P9');
select ok(
  not exists (select 1 from public.get_nearby_courses() where id = pg_temp.cid('c3')),
  'state_holds: with two reporters left the course stays hidden'
);
select pg_temp.as_user('A');
select results_eq(
  $$ select hidden_reason, moderation_reasons from public.get_my_courses() where id = pg_temp.cid('c3') $$,
  $$ values ('reports_pending'::text, array['misleading', 'offensive']::text[]) $$,
  'state_holds: the organiser reads the reasons that remain'
);

-- ---------------------------------------------------------------------------
-- Restore and protection
-- ---------------------------------------------------------------------------

reset role;
select is(
  public.operator_restore_content('course', pg_temp.cid('c3'), 'Sprawdzone: treść zgodna z zasadami'),
  'restored',
  'restore: the operator restores the pending course'
);
select ok(
  (select count(*) = 2 and bool_and(decision = 'dismissed' and decided_at is not null)
   from public.content_reports where item_id = pg_temp.cid('c3')),
  'restore: its undecided reports are dismissed'
);

set local role authenticated;
select pg_temp.as_user('P9');
select ok(
  exists (select 1 from public.get_nearby_courses() where id = pg_temp.cid('c3')),
  'restore: the course is listed again'
);

select pg_temp.as_user('P11');
select public.report_content('course', pg_temp.cid('c3'), 'offensive', null);
select pg_temp.as_user('P12');
select public.report_content('course', pg_temp.cid('c3'), 'offensive', null);
select pg_temp.as_user('P13');
select public.report_content('course', pg_temp.cid('c3'), 'offensive', null);

select pg_temp.as_user('P9');
select ok(
  exists (select 1 from public.get_nearby_courses() where id = pg_temp.cid('c3')),
  'protected: three new reporters do not hide a restored course'
);

-- The organiser changes the text. Undecided reports count whatever text they were about, so the
-- next report reaches the threshold.
select pg_temp.as_user('A');
select public.update_course(pg_temp.cid('c3'), 'Kurs zgłaszany', 'Nowy opis kursu po decyzji operatora', 60, null, 'Świetlica, sobota 10:00');
select pg_temp.as_user('P14');
select public.report_content('course', pg_temp.cid('c3'), 'offensive', null);

select pg_temp.as_user('P9');
select ok(
  not exists (select 1 from public.get_nearby_courses() where id = pg_temp.cid('c3')),
  'protected: after the organiser changes the text, reports hide the course again'
);
select pg_temp.as_user('A');
select is(
  (select hidden_reason from public.get_my_courses() where id = pg_temp.cid('c3')),
  'reports_pending',
  'protected: and the organiser is told so'
);

-- ---------------------------------------------------------------------------
-- Operator hide
-- ---------------------------------------------------------------------------

select pg_temp.as_user('P16');
select public.report_content('course', pg_temp.cid('c4'), 'personal_data', 'W opisie jest adres sąsiada');

reset role;
select throws_ok(
  $$ select public.operator_hide_content('course', pg_temp.cid('c4'), 'personal_data', '  ') $$,
  'P0001', 'note_required', 'operator_hide: a note is required'
);
select throws_ok(
  $$ select public.operator_hide_content('course', pg_temp.cid('c4'), 'boring', 'Notatka operatora') $$,
  'P0001', 'report_reason_invalid', 'operator_hide: the reason comes from the list'
);
select throws_ok(
  $$ select public.operator_restore_content('person', pg_temp.cid('c4'), 'Notatka operatora') $$,
  'P0001', 'report_kind_invalid', 'operator_restore: the kind must be known'
);
select is(
  public.operator_hide_content('course', pg_temp.cid('c4'), 'personal_data', 'W opisie jest prywatny adres'),
  'hidden',
  'operator_hide: the operator hides the course'
);
select ok(
  (select decision = 'upheld' and decided_at is not null from public.content_reports where item_id = pg_temp.cid('c4')),
  'operator_hide: its undecided report is upheld'
);

set local role authenticated;
select pg_temp.as_user('P9');
select ok(
  not exists (select 1 from public.get_nearby_courses() where id = pg_temp.cid('c4')),
  'operator_hide: the course is hidden from neighbours'
);
select pg_temp.as_user('A');
select results_eq(
  $$ select hidden_reason, moderation_reasons, awaiting_review from public.get_my_courses() where id = pg_temp.cid('c4') $$,
  $$ values ('operator_hidden'::text, array['personal_data']::text[], false) $$,
  'operator_hide: the organiser gets operator_hidden and the operator''s reason'
);
select pg_temp.as_user('P15');
select results_eq(
  $$ select meeting_details, moderation, available from public.get_my_course_signups() where id = pg_temp.cid('c4') $$,
  $$ values (null::text, 'operator_hidden'::text, false) $$,
  'operator_hide: a sign-up loses the meeting details'
);
select throws_ok(
  $$ select public.report_content('course', pg_temp.cid('c4'), 'personal_data', null) $$,
  'P0001', 'report_not_found', 'operator_hide: a decided course cannot be reported, even by a sign-up'
);

select pg_temp.as_user('A');
select public.update_course(pg_temp.cid('c4'), 'Kurs ukrywany', 'Poprawiony opis kursu bez adresu', 60, null, 'Garaż za blokiem, niedziela 12:00');
select results_eq(
  $$ select hidden_reason, awaiting_review from public.get_my_courses() where id = pg_temp.cid('c4') $$,
  $$ values ('operator_hidden'::text, true) $$,
  'operator_hide: an edit marks the course as corrected and does not restore it'
);

reset role;
update public.profiles set paused_at = now() where user_id = pg_temp.uid('A');
update public.courses set is_open = false where id = pg_temp.cid('c4');
set local role authenticated;
select pg_temp.as_user('A');
select is(
  (select hidden_reason from public.get_my_courses() where id = pg_temp.cid('c4')),
  'operator_hidden',
  'operator_hide: a paused organiser with a closed course still reads operator_hidden first'
);
reset role;
update public.profiles set paused_at = null, paused_until = null where user_id = pg_temp.uid('A');
update public.courses set is_open = true where id = pg_temp.cid('c4');

select results_eq(
  $$ select state, operator_reason, edited_since_hidden, undecided_reports, active_signups
     from public.operator_list_moderated_courses() where item_id = pg_temp.cid('c4') $$,
  $$ values ('operator_hidden'::text, 'personal_data'::text, true, 0, 1) $$,
  'operator_hide: the operator sees the course as corrected'
);
select is(
  public.operator_restore_content('course', pg_temp.cid('c4'), 'Adres usunięty z opisu'),
  'restored',
  'operator_restore: the operator restores the corrected course'
);

set local role authenticated;
select pg_temp.as_user('P15');
select results_eq(
  $$ select meeting_details, moderation, available from public.get_my_course_signups() where id = pg_temp.cid('c4') $$,
  $$ values ('Garaż za blokiem, niedziela 12:00'::text, null::text, true) $$,
  'operator_restore: the sign-up reads the meeting details again'
);

-- ---------------------------------------------------------------------------
-- The copy of the text
-- ---------------------------------------------------------------------------

select pg_temp.as_user('P17');
select public.report_content('course', pg_temp.cid('c5'), 'unsafe', 'Miejsce spotkania jest niebezpieczne');
select pg_temp.as_user('P18');
select public.report_content('course', pg_temp.cid('c5'), 'misleading', null);
select public.report_content('course', pg_temp.cid('c6'), 'misleading', null);

select pg_temp.as_user('A');
select public.update_course(pg_temp.cid('c5'), 'Kurs z kopią', 'Opis kursu zmieniony po zgłoszeniu', 60, null, 'Klub osiedlowy, wtorek 18:00');

reset role;
select is(
  (select item_snapshot from public.content_reports where item_id = pg_temp.cid('c5') and reporter_id = pg_temp.uid('P18')),
  jsonb_build_object('title', 'Kurs z kopią', 'description', 'Pierwotny opis kursu przed zmianą'),
  'snapshot: the text of the moment of the report, with no meeting details for a neighbour'
);
select is(
  (select item_snapshot ->> 'meeting_details' from public.content_reports
   where item_id = pg_temp.cid('c5') and reporter_id = pg_temp.uid('P17')),
  'Klub osiedlowy, wtorek 18:00',
  'snapshot: with the meeting details for a reporter who was signed up'
);
select results_eq(
  $$ select item_state, changed_since_report, current_description, reason
     from public.operator_list_content_reports()
     where item_id = pg_temp.cid('c5') and reporter_id = pg_temp.uid('P18') $$,
  $$ values ('visible'::text, true, 'Opis kursu zmieniony po zgłoszeniu'::text, 'misleading'::text) $$,
  'operator_list: a report shows the item as it is now and that its text changed since'
);
select ok(
  (select bool_and(decision is null) from (select decision from public.operator_list_content_reports() limit 5) as first_rows)
    and (select count(*) from public.operator_list_content_reports() where decision is not null) > 0,
  'operator_list: undecided reports come first'
);

set local role authenticated;
select pg_temp.as_user('A');
select public.delete_course(pg_temp.cid('c5'));
select public.delete_course(pg_temp.cid('c6'));
reset role;

select results_eq(
  $$ select item_state, count(*) from public.operator_list_content_reports()
     where item_id in (pg_temp.cid('c5'), pg_temp.cid('c6')) group by item_state $$,
  $$ values ('deleted'::text, 3::bigint) $$,
  'snapshot: reports survive the deletion of the course'
);
select is(
  public.operator_hide_content('course', pg_temp.cid('c5'), 'unsafe', 'Kurs usunięty, zgłoszenia zasadne'),
  'item_deleted',
  'item_deleted: hiding a deleted course answers item_deleted'
);
select ok(
  (select bool_and(decision = 'upheld') from public.content_reports where item_id = pg_temp.cid('c5'))
    and (select count(*) = 1 from public.content_moderation_events where item_id = pg_temp.cid('c5') and action = 'hide'),
  'item_deleted: its reports are upheld and the decision is recorded'
);
select is(
  public.operator_restore_content('course', pg_temp.cid('c6'), 'Kurs usunięty, zgłoszenie bezzasadne'),
  'item_deleted',
  'item_deleted: restoring a deleted course answers item_deleted'
);
select ok(
  (select bool_and(decision = 'dismissed') from public.content_reports where item_id = pg_temp.cid('c6'))
    and (select count(*) = 1 from public.content_moderation_events where item_id = pg_temp.cid('c6') and action = 'restore'),
  'item_deleted: its report is dismissed and the decision is recorded'
);

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

select is(
  public.operator_restore_content('course', pg_temp.cid('c7'), 'Nic do zrobienia'),
  'nothing_to_decide',
  'nothing_to_decide: restoring a visible course with no report'
);
select is(
  public.operator_hide_content('course', gen_random_uuid(), 'offensive', 'Pomyłka w identyfikatorze'),
  'nothing_to_decide',
  'nothing_to_decide: hiding an id that never existed'
);

-- c1 is visible, with three undecided reports from two residents.
select is(
  public.operator_restore_content('course', pg_temp.cid('c1'), 'Zgłoszenia bezzasadne'),
  'restored',
  'restore_visible: a visible course with reports can be decided'
);
select ok(
  (select count(*) = 3 and bool_and(decision = 'dismissed') from public.content_reports where item_id = pg_temp.cid('c1'))
    and (select reports_cleared_at is not null from public.courses where id = pg_temp.cid('c1')),
  'restore_visible: its reports are dismissed and the course is protected'
);

select results_eq(
  $$ select action, count(*) from public.content_moderation_events group by action order by action $$,
  $$ values ('hide'::text, 2::bigint), ('restore'::text, 4::bigint) $$,
  'events: one row per decision, none for nothing_to_decide'
);
select ok(
  (select bool_and(reason is not null) from public.content_moderation_events where action = 'hide')
    and (select bool_and(reason is null) from public.content_moderation_events where action = 'restore'),
  'events: a hide carries its reason, a restore none'
);

-- ---------------------------------------------------------------------------
-- Purge
-- ---------------------------------------------------------------------------

update public.content_reports set decided_at = now() - interval '91 days'
where item_id = pg_temp.cid('c5') and reporter_id = pg_temp.uid('P17');
update public.content_reports set decided_at = now() - interval '89 days'
where item_id = pg_temp.cid('c5') and reporter_id = pg_temp.uid('P18');

set local role authenticated;
select pg_temp.as_user('P19');
select lives_ok(
  $$ select public.report_content('course', pg_temp.cid('c7'), 'other', 'Kurs powtarza inne ogłoszenie') $$,
  'purge: a later report runs the purge'
);
reset role;

select ok(
  not exists (select 1 from public.content_reports where item_id = pg_temp.cid('c5') and reporter_id = pg_temp.uid('P17')),
  'purge: a report decided 91 days ago is gone'
);
select ok(
  exists (select 1 from public.content_reports where item_id = pg_temp.cid('c5') and reporter_id = pg_temp.uid('P18'))
    and exists (select 1 from public.content_reports where item_id = pg_temp.cid('c7') and decision is null),
  'purge: one decided 89 days ago and an undecided one stay'
);
select is(
  (select count(*) from public.content_moderation_events where item_id = pg_temp.cid('c5')),
  1::bigint,
  'purge: the decision outlives its reports'
);

-- ---------------------------------------------------------------------------
-- Open-course limit and expiry under moderation
-- ---------------------------------------------------------------------------

set local role authenticated;
select pg_temp.as_user('O');
select lives_ok(
  $$
    insert into course_ids values
      ('o1', public.create_course('pierwsza-pomoc', 'Opatrunki I', 'Pierwsza część kursu opatrunków', 60, null, null)),
      ('o2', public.create_course('pierwsza-pomoc', 'Opatrunki II', 'Druga część kursu opatrunków', 60, null, null)),
      ('o3', public.create_course('pierwsza-pomoc', 'Opatrunki III', 'Trzecia część kursu opatrunków', 60, null, null))
  $$,
  'open_course_limit: an organiser creates three courses'
);
reset role;
select public.operator_hide_content('course', pg_temp.cid('o1'), 'misleading', 'To nie jest kurs');
set local role authenticated;
select pg_temp.as_user('O');
select throws_ok(
  $$ select public.create_course('pierwsza-pomoc', 'Opatrunki IV', 'Czwarta część kursu opatrunków', 60, null, null) $$,
  'P0001', 'course_limit_reached', 'open_course_limit: a course under moderation still counts toward three'
);
select results_eq(
  $$ select hidden_reason, is_expired from public.get_my_courses() where id = pg_temp.cid('o1') $$,
  $$ values ('operator_hidden'::text, false) $$,
  'is_expired: false for a hidden course inside its 90 days'
);

reset role;
update public.courses set opened_at = now() - interval '91 days' where id = pg_temp.cid('o1');
set local role authenticated;
select pg_temp.as_user('O');
select results_eq(
  $$ select hidden_reason, is_expired from public.get_my_courses() where id = pg_temp.cid('o1') $$,
  $$ values ('operator_hidden'::text, true) $$,
  'is_expired: true once the 90 days pass, though the first reason is still operator_hidden'
);
select lives_ok(
  $$ select public.create_course('pierwsza-pomoc', 'Opatrunki IV', 'Czwarta część kursu opatrunków', 60, null, null) $$,
  'open_course_limit: an expired course under moderation no longer counts'
);

select * from finish();
rollback;
