-- Content reports and moderation state (roadmap S-23, FR-023).
--
-- A signed-in resident reports a neighbour course with a reason from a fixed list. A course
-- reported by three residents is hidden until the operator decides; the operator hides or restores
-- it from the SQL editor; the organiser sees that it is hidden and the reasons, never who reported.
--
--   * Both new tables grant nothing to clients. A resident writes through `report_content`; the
--     operator reads and decides through functions no client can execute, as with the coordinator
--     role (20260928120000).
--   * The moderation state is stored on the course, not computed from the number of reports:
--     reports cascade away when a reporter unregisters, and a count would bring the course back
--     with no decision. `course_hidden_reason` checks the state first, so the neighbours' list,
--     signing up and the sign-ups' `available` flag follow with no condition of their own.
--   * A resident reports a given text of a course once, and may report again after the organiser
--     changes it. A report keeps a copy of the text and has no foreign key to the course, so the
--     operator judges what the neighbour saw, even after an edit or a deletion.
--   * A restored course is protected: reports no longer hide it until its organiser changes the
--     title, the description or the meeting details. A course the operator hid stays hidden
--     whatever its organiser changes; only the operator restores it.
--   * Limits: five reports per resident per rolling 24 hours.
--   * A report is erased 90 days after the operator's decision, and at once when the reporter or
--     the organiser unregisters (both cascade from `profiles`). There are no scheduled jobs, so the
--     purge runs with each report and each read of the operator's list. The decision itself stays
--     in `content_moderation_events`, which holds no account identifier.
--   * Moderation timestamps use clock_timestamp(), not now(): a report that waited for the course's
--     row lock behind an edit copies the new text, so it must also be stamped after that edit.
--   * `content_reports.kind` accepts only `course`. S-24 widens the check and adds its own branch
--     to the functions for help requests.
--   * A new consent version for the `/prywatnosc` wording that describes reports.
--
-- Expand only: two tables, five nullable columns, new functions, two replaced function bodies with
-- unchanged signatures, three read functions recreated with added result columns, and one consent
-- version row. No version is retired: the code on production sends 2026-10-21 until the promotion
-- that carries this change.
--
-- The reason slugs are permanent once this migration reaches staging. The same list lives in
-- src/lib/report-reasons.ts; change both together.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.content_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles (user_id) on delete cascade,
  -- The item's author. Cascades too: a report about a resident is that resident's personal data.
  subject_id uuid not null references public.profiles (user_id) on delete cascade,
  kind text not null check (kind in ('course')),
  -- Deliberately not a foreign key: the report outlives its item.
  item_id uuid not null,
  reason text not null
    check (reason in ('paid_or_advert', 'personal_data', 'offensive', 'unsafe', 'misleading', 'other')),
  note text,
  item_snapshot jsonb not null,
  created_at timestamptz not null default clock_timestamp(),
  decision text check (decision in ('upheld', 'dismissed')),
  decided_at timestamptz,
  constraint content_reports_decision_complete check ((decision is null) = (decided_at is null))
);

comment on table public.content_reports is
  'Reports of content that breaks the community rules. Read and decided only by the operator, through operator_* functions. Never edit by hand.';
comment on column public.content_reports.item_snapshot is
  'The item''s text at the moment of the report: title and description, plus meeting_details when the reporter held an active sign-up.';

create index content_reports_open_item_idx on public.content_reports (kind, item_id) where decision is null;
create index content_reports_reporter_id_created_at_idx on public.content_reports (reporter_id, created_at);
create index content_reports_subject_id_idx on public.content_reports (subject_id);
create index content_reports_decided_at_idx on public.content_reports (decided_at) where decided_at is not null;

-- Append-only history of the operator's decisions. No account identifier of any kind: neither the
-- reporter nor the author of the item. `item_id` has no foreign key, so the history outlives the item.
create table public.content_moderation_events (
  id bigint generated always as identity primary key,
  kind text not null check (kind in ('course')),
  item_id uuid not null,
  action text not null check (action in ('hide', 'restore')),
  reason text
    check (reason in ('paid_or_advert', 'personal_data', 'offensive', 'unsafe', 'misleading', 'other')),
  note text not null,
  occurred_at timestamptz not null default clock_timestamp(),
  constraint content_moderation_events_reason_on_hide check ((action = 'hide') = (reason is not null))
);

create index content_moderation_events_item_idx on public.content_moderation_events (kind, item_id);

-- RLS on with no policies, and no client privileges (audit F-12).
alter table public.content_reports enable row level security;
alter table public.content_moderation_events enable row level security;
revoke all on public.content_reports, public.content_moderation_events from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Moderation state of a course
-- ---------------------------------------------------------------------------

alter table public.courses
  add column content_changed_at timestamptz,
  add column reports_hidden_at timestamptz,
  add column reports_cleared_at timestamptz,
  add column operator_hidden_at timestamptz,
  add column operator_hidden_reason text
    check (operator_hidden_reason in ('paid_or_advert', 'personal_data', 'offensive', 'unsafe', 'misleading', 'other')),
  add constraint courses_operator_hidden_complete
    check ((operator_hidden_at is null) = (operator_hidden_reason is null));

comment on column public.courses.content_changed_at is
  'When the title, description or meeting details last changed through update_course. Null: never.';
comment on column public.courses.reports_hidden_at is
  'Set when the third resident reported the course: hidden until the operator decides.';
comment on column public.courses.reports_cleared_at is
  'When the operator last restored the course. Reports do not hide it again until its text changes.';
comment on column public.courses.operator_hidden_at is
  'Set when the operator hid the course. Only operator_restore_content clears it.';

-- ---------------------------------------------------------------------------
-- Replaced bodies (signatures, owners and grants unchanged)
-- ---------------------------------------------------------------------------

-- update_course from 20261021120000, plus `content_changed_at`: stamped when the normalised title,
-- description or meeting details differ from the stored ones. Duration and capacity are not text;
-- closing, reopening and renewing go through other functions and never stamp it.
create or replace function public.update_course(
  p_id uuid,
  p_title text,
  p_description text,
  p_duration_minutes integer,
  p_capacity integer,
  p_meeting_details text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_course public.courses;
  v_title text;
  v_description text;
  v_meeting_details text;
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  select * into v_course from public.courses c where c.id = p_id and c.organiser_id = v_user_id for update;
  if not found then
    raise exception 'course_not_found';
  end if;

  if p_duration_minutes is null or p_duration_minutes not between 15 and 480 or p_duration_minutes % 15 <> 0 then
    raise exception 'course_duration_invalid';
  end if;

  if p_capacity is not null and p_capacity not between 1 and 50 then
    raise exception 'course_capacity_invalid';
  end if;

  if p_capacity is not null and p_capacity < public.course_active_signups(p_id) then
    raise exception 'course_capacity_below_signups';
  end if;

  v_title := public.check_course_text(p_title, 5, 80, 'title');
  v_description := public.check_course_text(p_description, 20, 1000, 'description');
  v_meeting_details := public.check_course_text(p_meeting_details, 0, 500, 'meeting');

  update public.courses
  set title = v_title,
      description = v_description,
      duration_minutes = p_duration_minutes,
      capacity = p_capacity,
      meeting_details = v_meeting_details,
      content_changed_at = case
        when v_title is distinct from v_course.title
          or v_description is distinct from v_course.description
          or v_meeting_details is distinct from v_course.meeting_details
        then clock_timestamp()
        else content_changed_at
      end
  where id = p_id;
end;
$$;

-- course_hidden_reason from 20261021120000, with the moderation states checked first, so the
-- organiser always sees them before any other reason: operator_hidden, reports_pending, then
-- closed, expired, paused, skill_removed, no_location, recent_move, square_hidden.
create or replace function public.course_hidden_reason(p_course public.courses)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when p_course.operator_hidden_at is not null then 'operator_hidden'
    when p_course.reports_hidden_at is not null then 'reports_pending'
    when not p_course.is_open then 'closed'
    when p_course.opened_at <= now() - interval '90 days' then 'expired'
    when public.pause_active(p.paused_at, p.paused_until, now()) then 'paused'
    when not exists (
      select 1 from public.profile_skills s
      where s.user_id = p_course.organiser_id and s.skill_slug = p_course.skill_slug
    ) then 'skill_removed'
    when p.location is null then 'no_location'
    when p.location_changed_at > now() - interval '7 days' then 'recent_move'
    when not exists (
      select 1
      from public.density_square(p.location) q
      join public.skills_density_cells c on c.category = '' and c.sx = q.sx and c.sy = q.sy
    ) then 'square_hidden'
  end
  from public.profiles p
  where p.user_id = p_course.organiser_id
$$;

-- ---------------------------------------------------------------------------
-- Helpers (internal: no client may execute them)
-- ---------------------------------------------------------------------------

-- Whether a resident already reported the current text of an item: a report of theirs made after
-- the item's last change of text (or any report, when the text never changed).
create function public.content_reported_by(
  p_kind text,
  p_item_id uuid,
  p_reporter_id uuid,
  p_content_changed_at timestamptz
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.content_reports r
    where r.reporter_id = p_reporter_id
      and r.kind = p_kind
      and r.item_id = p_item_id
      and (p_content_changed_at is null or r.created_at > p_content_changed_at)
  )
$$;

-- Erases reports decided more than 90 days ago. Called by report_content and by the operator's
-- list, since the database has no scheduled jobs.
create function public.purge_content_reports()
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  delete from public.content_reports r where r.decided_at < now() - interval '90 days'
$$;

-- ---------------------------------------------------------------------------
-- Read functions with added columns
-- ---------------------------------------------------------------------------

-- A changed result type needs drop and create, which loses the owner and the grants: both are set
-- again at the end of this file. Existing columns keep their names, types and order, so code that
-- does not know the new ones keeps working.

drop function public.get_my_courses();

-- get_my_courses from 20261021120000, plus:
--   is_expired          the 90 days have passed, whatever hidden_reason says first (the app counts
--                       open courses from it);
--   moderation_reasons  while reports_pending: the distinct reasons of undecided reports; while
--                       operator_hidden: the operator's reason; otherwise null;
--   awaiting_review     operator-hidden, and the text changed since.
-- Never a note, a reporter or a count of reports.
create function public.get_my_courses()
returns table (
  id uuid,
  skill_slug text,
  title text,
  description text,
  duration_minutes integer,
  capacity integer,
  meeting_details text,
  is_open boolean,
  expires_on date,
  signup_count integer,
  hidden_reason text,
  is_expired boolean,
  moderation_reasons text[],
  awaiting_review boolean
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  perform public.ensure_skills_density_fresh(null);

  return query
  select
    c.id,
    c.skill_slug,
    c.title,
    c.description,
    c.duration_minutes,
    c.capacity,
    c.meeting_details,
    c.is_open,
    ((c.opened_at + interval '90 days') at time zone 'Europe/Warsaw')::date,
    public.course_active_signups(c.id),
    public.course_hidden_reason(c),
    c.opened_at <= now() - interval '90 days',
    case
      when c.operator_hidden_at is not null then array[c.operator_hidden_reason]
      when c.reports_hidden_at is not null then coalesce(
        (
          select array_agg(distinct r.reason order by r.reason)
          from public.content_reports r
          where r.kind = 'course' and r.item_id = c.id and r.decision is null
        ),
        '{}'::text[]
      )
    end,
    c.operator_hidden_at is not null and coalesce(c.content_changed_at > c.operator_hidden_at, false)
  from public.courses c
  where c.organiser_id = v_user_id
  order by c.created_at desc, c.id;
end;
$$;

drop function public.get_nearby_courses();

-- get_nearby_courses from 20261021120000, plus `reported`: the caller reported the current text.
create function public.get_nearby_courses()
returns table (
  id uuid,
  skill_name text,
  category_name text,
  title text,
  description text,
  duration_minutes integer,
  places_left integer,
  is_full boolean,
  signed_up boolean,
  cell jsonb,
  reported boolean
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_sx integer;
  v_sy integer;
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  perform public.ensure_skills_density_fresh(null);

  -- Same answer as course_visible_to for an ineligible viewer, without a call per course.
  if public.course_resident_eligible(v_user_id) <> 'ok' then
    return;
  end if;

  select q.sx, q.sy into v_sx, v_sy
  from public.profiles v
  cross join lateral public.density_square(v.location) q
  where v.user_id = v_user_id;

  return query
  select
    c.id,
    s.name_pl,
    k.name_pl,
    c.title,
    c.description,
    c.duration_minutes,
    case when c.capacity is not null then greatest(c.capacity - n.active, 0) end,
    coalesce(c.capacity <= n.active, false),
    exists (
      select 1 from public.course_signups cs
      where cs.course_id = c.id and cs.user_id = v_user_id and cs.withdrawn_at is null
    ),
    public.density_block_geojson(q.sx, q.sy, 1),
    public.content_reported_by('course', c.id, v_user_id, c.content_changed_at)
  from public.courses c
  join public.skills s on s.slug = c.skill_slug
  join public.skill_categories k on k.slug = s.category_slug
  join public.profiles o on o.user_id = c.organiser_id
  cross join lateral public.density_square(o.location) q
  cross join lateral (select public.course_active_signups(c.id) as active) n
  -- Cheap pre-filters narrow the candidates to open, unexpired courses in the viewer's 3×3 block;
  -- course_visible_to stays the single rule that decides.
  where c.is_open
    and c.opened_at > now() - interval '90 days'
    and c.organiser_id <> v_user_id
    and q.sx between v_sx - 1 and v_sx + 1
    and q.sy between v_sy - 1 and v_sy + 1
    and public.course_visible_to(c, v_user_id)
  order by q.sx, q.sy, c.title, c.id;
end;
$$;

drop function public.get_my_course_signups();

-- get_my_course_signups from 20261021120000, plus:
--   reported    the caller reported the current text;
--   moderation  operator_hidden, reports_pending or null, read from the columns and not from the
--               first hidden reason.
-- The meeting details stay while the operator has not decided, so a false report does not break up
-- a meeting, and are withheld once the operator hid the course.
create function public.get_my_course_signups()
returns table (
  id uuid,
  skill_name text,
  category_name text,
  title text,
  description text,
  duration_minutes integer,
  meeting_details text,
  available boolean,
  reported boolean,
  moderation text
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  perform public.ensure_skills_density_fresh(null);

  return query
  select
    c.id,
    s.name_pl,
    k.name_pl,
    c.title,
    c.description,
    c.duration_minutes,
    case when c.operator_hidden_at is null then c.meeting_details end,
    public.course_hidden_reason(c) is null,
    public.content_reported_by('course', c.id, v_user_id, c.content_changed_at),
    case
      when c.operator_hidden_at is not null then 'operator_hidden'
      when c.reports_hidden_at is not null then 'reports_pending'
    end
  from public.course_signups cs
  join public.courses c on c.id = cs.course_id
  join public.skills s on s.slug = c.skill_slug
  join public.skill_categories k on k.slug = s.category_slug
  where cs.user_id = v_user_id and cs.withdrawn_at is null
  order by cs.signed_up_at desc, c.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Reporting (client RPC)
-- ---------------------------------------------------------------------------

-- Reports an item. Raises, in this order: not_authenticated, report_kind_invalid,
-- report_reason_invalid, report_note_invalid, report_note_contact, report_note_required (the
-- reason `other` needs a note), report_not_found, report_own, report_not_found (the caller neither
-- sees the course nor holds an active sign-up to one the operator has not hidden),
-- report_already_sent (once per text), report_rate_limited (five per 24 hours).
--
-- Lock order as in sign_up_for_course: the course row first, the per-reporter advisory lock
-- second. The row lock makes the count of distinct reporters exact when reports arrive together.
create function public.report_content(p_kind text, p_item_id uuid, p_reason text, p_note text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_note text;
  v_course public.courses;
  v_signed_up boolean;
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  if p_kind is distinct from 'course' then
    raise exception 'report_kind_invalid';
  end if;

  if p_reason is null
     or p_reason not in ('paid_or_advert', 'personal_data', 'offensive', 'unsafe', 'misleading', 'other') then
    raise exception 'report_reason_invalid';
  end if;

  v_note := public.check_course_text(p_note, 0, 300, 'report_note');

  if p_reason = 'other' and v_note is null then
    raise exception 'report_note_required';
  end if;

  perform public.ensure_skills_density_fresh(null);

  select * into v_course from public.courses c where c.id = p_item_id for update;
  if not found then
    raise exception 'report_not_found';
  end if;

  if v_course.organiser_id = v_user_id then
    raise exception 'report_own';
  end if;

  v_signed_up := exists (
    select 1 from public.course_signups s
    where s.course_id = p_item_id and s.user_id = v_user_id and s.withdrawn_at is null
  );

  -- People signed up read the meeting details of a closed or pending course, so they may report
  -- it. Once the operator hid the course there is nothing left to decide.
  if not (
    public.course_visible_to(v_course, v_user_id)
    or (v_signed_up and v_course.operator_hidden_at is null)
  ) then
    raise exception 'report_not_found';
  end if;

  -- Serialises one resident's reports, so parallel requests cannot both pass the checks below.
  perform pg_advisory_xact_lock(hashtextextended('content_report:' || v_user_id::text, 0));

  if public.content_reported_by('course', p_item_id, v_user_id, v_course.content_changed_at) then
    raise exception 'report_already_sent';
  end if;

  if (
    select count(*) from public.content_reports r
    where r.reporter_id = v_user_id and r.created_at > now() - interval '24 hours'
  ) >= 5 then
    raise exception 'report_rate_limited';
  end if;

  insert into public.content_reports (reporter_id, subject_id, kind, item_id, reason, note, item_snapshot)
  values (
    v_user_id,
    v_course.organiser_id,
    'course',
    p_item_id,
    p_reason,
    v_note,
    jsonb_build_object('title', v_course.title, 'description', v_course.description)
      || case
           when v_signed_up then jsonb_build_object('meeting_details', v_course.meeting_details)
           else '{}'::jsonb
         end
  );

  -- Hidden until the operator decides, at three distinct residents with undecided reports. Not
  -- while the course is protected: restored by the operator, and its text unchanged since.
  if v_course.operator_hidden_at is null
     and v_course.reports_hidden_at is null
     and not coalesce(
       v_course.reports_cleared_at is not null
         and (v_course.content_changed_at is null or v_course.content_changed_at <= v_course.reports_cleared_at),
       false
     )
     and (
       select count(distinct r.reporter_id) from public.content_reports r
       where r.kind = 'course' and r.item_id = p_item_id and r.decision is null
     ) >= 3 then
    update public.courses set reports_hidden_at = clock_timestamp() where id = p_item_id;
  end if;

  perform public.purge_content_reports();
end;
$$;

-- ---------------------------------------------------------------------------
-- Operator functions (SQL editor, as postgres; no client may execute them)
-- ---------------------------------------------------------------------------

-- Every stored report, undecided first, with the item as it is now. `item_state` is deleted,
-- operator_hidden, reports_pending or visible (not under moderation; the course may still be
-- closed or expired). `changed_since_report`: the item's text changed after this report, so
-- `item_snapshot` is what the reporter saw and the current_* columns are not.
create function public.operator_list_content_reports()
returns table (
  report_id uuid,
  kind text,
  item_id uuid,
  reason text,
  note text,
  created_at timestamptz,
  decision text,
  decided_at timestamptz,
  item_snapshot jsonb,
  item_state text,
  changed_since_report boolean,
  current_title text,
  current_description text,
  current_meeting_details text,
  reporter_id uuid,
  subject_id uuid
)
language plpgsql
volatile
security invoker
set search_path = ''
as $$
begin
  perform public.purge_content_reports();

  return query
  select
    r.id,
    r.kind,
    r.item_id,
    r.reason,
    r.note,
    r.created_at,
    r.decision,
    r.decided_at,
    r.item_snapshot,
    case
      when c.id is null then 'deleted'
      when c.operator_hidden_at is not null then 'operator_hidden'
      when c.reports_hidden_at is not null then 'reports_pending'
      else 'visible'
    end,
    coalesce(c.content_changed_at > r.created_at, false),
    c.title,
    c.description,
    c.meeting_details,
    r.reporter_id,
    r.subject_id
  from public.content_reports r
  left join public.courses c on r.kind = 'course' and c.id = r.item_id
  order by (r.decision is null) desc, r.created_at, r.id;
end;
$$;

-- Every course under moderation, including one with no report left (its reporters unregistered).
-- `edited_since_hidden`: the organiser changed the text after the course was hidden.
create function public.operator_list_moderated_courses()
returns table (
  kind text,
  item_id uuid,
  state text,
  operator_reason text,
  hidden_at timestamptz,
  edited_since_hidden boolean,
  undecided_reports integer,
  active_signups integer,
  title text,
  description text,
  meeting_details text
)
language sql
stable
security invoker
set search_path = ''
as $$
  select
    'course',
    c.id,
    case when c.operator_hidden_at is not null then 'operator_hidden' else 'reports_pending' end,
    c.operator_hidden_reason,
    coalesce(c.operator_hidden_at, c.reports_hidden_at),
    coalesce(c.content_changed_at > coalesce(c.operator_hidden_at, c.reports_hidden_at), false),
    (
      select count(*)::integer from public.content_reports r
      where r.kind = 'course' and r.item_id = c.id and r.decision is null
    ),
    public.course_active_signups(c.id),
    c.title,
    c.description,
    c.meeting_details
  from public.courses c
  where c.operator_hidden_at is not null or c.reports_hidden_at is not null
  order by coalesce(c.operator_hidden_at, c.reports_hidden_at), c.id
$$;

-- Validates what both decisions share: the kind, the item id and the operator's note.
create function public.content_decision_check(p_kind text, p_item_id uuid, p_note text)
returns void
language plpgsql
immutable
security invoker
set search_path = ''
as $$
begin
  if p_kind is distinct from 'course' then
    raise exception 'report_kind_invalid';
  end if;

  if p_item_id is null then
    raise exception 'item_required';
  end if;

  if p_note is null or btrim(p_note) = '' then
    raise exception 'note_required';
  end if;
end;
$$;

-- Hides an item for everyone, with a reason from the list: works with no report at all. Marks the
-- item's undecided reports upheld and appends a `hide` event. Hiding an item that is already
-- hidden replaces the reason and the time, which also ends "corrected, waiting for the operator".
--
-- Returns what happened, and raises the same word as a notice: `hidden`; `item_deleted` when the
-- item no longer exists (its reports are decided and the event is appended all the same);
-- `nothing_to_decide` when it does not exist and has no undecided report (nothing is written).
create function public.operator_hide_content(p_kind text, p_item_id uuid, p_reason text, p_note text)
returns text
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_exists boolean;
  v_decided integer;
begin
  perform public.content_decision_check(p_kind, p_item_id, p_note);

  if p_reason is null
     or p_reason not in ('paid_or_advert', 'personal_data', 'offensive', 'unsafe', 'misleading', 'other') then
    raise exception 'report_reason_invalid';
  end if;

  update public.courses
  set operator_hidden_at = clock_timestamp(),
      operator_hidden_reason = p_reason,
      reports_hidden_at = null
  where id = p_item_id;
  v_exists := found;

  update public.content_reports
  set decision = 'upheld', decided_at = clock_timestamp()
  where kind = p_kind and item_id = p_item_id and decision is null;
  get diagnostics v_decided = row_count;

  if not v_exists and v_decided = 0 then
    raise notice 'nothing_to_decide';
    return 'nothing_to_decide';
  end if;

  insert into public.content_moderation_events (kind, item_id, action, reason, note)
  values (p_kind, p_item_id, 'hide', p_reason, btrim(p_note));

  if not v_exists then
    raise notice 'item_deleted';
    return 'item_deleted';
  end if;

  raise notice 'hidden';
  return 'hidden';
end;
$$;

-- Restores an item: clears both hidden states, protects it from hiding by reports until its text
-- changes, marks its undecided reports dismissed and appends a `restore` event. On a visible
-- course with one or two reports it dismisses them and protects the course.
--
-- Returns what happened, and raises the same word as a notice: `restored`; `item_deleted` when the
-- item no longer exists (its reports are decided and the event is appended); `nothing_to_decide`
-- when nothing is hidden and no report is undecided (nothing is written).
create function public.operator_restore_content(p_kind text, p_item_id uuid, p_note text)
returns text
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_course public.courses;
  v_exists boolean;
  v_decided integer;
begin
  perform public.content_decision_check(p_kind, p_item_id, p_note);

  select * into v_course from public.courses c where c.id = p_item_id for update;
  v_exists := found;

  update public.content_reports
  set decision = 'dismissed', decided_at = clock_timestamp()
  where kind = p_kind and item_id = p_item_id and decision is null;
  get diagnostics v_decided = row_count;

  if v_decided = 0
     and not coalesce(v_course.operator_hidden_at is not null or v_course.reports_hidden_at is not null, false) then
    raise notice 'nothing_to_decide';
    return 'nothing_to_decide';
  end if;

  insert into public.content_moderation_events (kind, item_id, action, reason, note)
  values (p_kind, p_item_id, 'restore', null, btrim(p_note));

  if not v_exists then
    raise notice 'item_deleted';
    return 'item_deleted';
  end if;

  update public.courses
  set operator_hidden_at = null,
      operator_hidden_reason = null,
      reports_hidden_at = null,
      reports_cleared_at = clock_timestamp()
  where id = p_item_id;

  raise notice 'restored';
  return 'restored';
end;
$$;

-- ---------------------------------------------------------------------------
-- Consent version
-- ---------------------------------------------------------------------------

insert into public.consent_versions (version) values ('2026-11-29');

-- ---------------------------------------------------------------------------
-- Owners and privileges
-- ---------------------------------------------------------------------------

alter function public.content_reported_by(text, uuid, uuid, timestamptz) owner to postgres;
alter function public.purge_content_reports() owner to postgres;
alter function public.get_my_courses() owner to postgres;
alter function public.get_nearby_courses() owner to postgres;
alter function public.get_my_course_signups() owner to postgres;
alter function public.report_content(text, uuid, text, text) owner to postgres;
alter function public.operator_list_content_reports() owner to postgres;
alter function public.operator_list_moderated_courses() owner to postgres;
alter function public.content_decision_check(text, uuid, text) owner to postgres;
alter function public.operator_hide_content(text, uuid, text, text) owner to postgres;
alter function public.operator_restore_content(text, uuid, text) owner to postgres;

-- Supabase grants execute on new functions to anon and authenticated by default. Called directly,
-- content_reported_by would answer "did resident Y report item X", and the operator functions
-- would let any signed-in resident read reports and hide a neighbour's course over /rest/v1/rpc.
revoke execute on function public.content_reported_by(text, uuid, uuid, timestamptz) from public, anon, authenticated;
revoke execute on function public.purge_content_reports() from public, anon, authenticated;
revoke execute on function public.operator_list_content_reports() from public, anon, authenticated;
revoke execute on function public.operator_list_moderated_courses() from public, anon, authenticated;
revoke execute on function public.content_decision_check(text, uuid, text) from public, anon, authenticated;
revoke execute on function public.operator_hide_content(text, uuid, text, text) from public, anon, authenticated;
revoke execute on function public.operator_restore_content(text, uuid, text) from public, anon, authenticated;

revoke execute on function public.get_my_courses() from public, anon;
revoke execute on function public.get_nearby_courses() from public, anon;
revoke execute on function public.get_my_course_signups() from public, anon;
revoke execute on function public.report_content(text, uuid, text, text) from public, anon;

grant execute on function public.get_my_courses() to authenticated;
grant execute on function public.get_nearby_courses() to authenticated;
grant execute on function public.get_my_course_signups() to authenticated;
grant execute on function public.report_content(text, uuid, text, text) to authenticated;
