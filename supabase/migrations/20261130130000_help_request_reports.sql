-- Reports on help requests and offers (roadmap S-24, FR-024; the reports of S-23 widened).
--
-- The reports functions of 20261129120000 knew one kind, `course`. They now know three.
--
--   * A help request is reported by the neighbours who read it and hidden at three reporters,
--     exactly as a course: the same threshold, the same protection after a restore, the same "once
--     per text". Its moderation columns exist since 20261130120000, and `help_request_hidden_reason`
--     already checks them first, so the neighbours' list and offering follow with no new condition.
--   * Who may report a request: a neighbour who sees it, or a helper with a waiting or accepted
--     offer on it while the operator has not hidden it. A helper keeps reading the description, and
--     an accepted one the details, after the request left the neighbours' list.
--   * An offer is read by one person, the one asking, so its report has no threshold: it dismisses
--     the offer at once and goes to the operator. The offer's own id is the item id. An offer is
--     reported once.
--   * The operator hides and restores a request as a course. For an offer, "hide" removes it
--     (`operator_removed_at`, which the helper reads as `removed` with the reason) and "restore"
--     clears the removal; the dismissal by the person asking stays, since that was their decision.
--   * The limit of five reports per resident per rolling 24 hours is shared by the three kinds.
--   * A report still has no foreign key to its item: requests are erased 30 days after they end,
--     and the report keeps the copy of the text until 90 days after the operator's decision.
--
-- Expand only: two widened checks, five replaced function bodies with unchanged signatures and
-- result columns (so owners and grants stay), and one new operator list. The course branch of every
-- function is the code of 20261129120000, which the unchanged course suite proves. The read
-- functions of 20261130120000 already return their moderation columns and are not touched.
--
-- The kind slugs `help_request` and `help_offer` are permanent once this migration reaches staging.
-- The reason list also lives in src/lib/report-reasons.ts; change both together.

-- ---------------------------------------------------------------------------
-- Kinds
-- ---------------------------------------------------------------------------

-- The names are the ones Postgres gave the column checks of 20261129120000.
alter table public.content_reports
  drop constraint content_reports_kind_check,
  add constraint content_reports_kind_check check (kind in ('course', 'help_request', 'help_offer'));

alter table public.content_moderation_events
  drop constraint content_moderation_events_kind_check,
  add constraint content_moderation_events_kind_check check (kind in ('course', 'help_request', 'help_offer'));

comment on column public.content_reports.item_snapshot is
  'The item''s text at the moment of the report. Course: title and description, plus meeting_details when the reporter held an active sign-up. Help request: description, plus details when the reporter was an accepted helper who could still read them. Help offer: note and the request''s description.';

-- ---------------------------------------------------------------------------
-- Reporting (client RPC)
-- ---------------------------------------------------------------------------

-- Reports an item. Raises, in this order: not_authenticated, report_kind_invalid,
-- report_reason_invalid, report_note_invalid, report_note_contact, report_note_required (the
-- reason `other` needs a note), then per kind:
--
--   course        report_not_found, report_own, report_not_found (the caller neither sees the
--                 course nor holds an active sign-up to one the operator has not hidden);
--   help_request  report_not_found, report_own, report_not_found (the caller neither sees the
--                 request nor holds a waiting or accepted offer on one the operator has not hidden);
--   help_offer    report_not_found (not an offer on the caller's request), report_already_sent,
--                 report_not_found (the offer is not waiting, accepted or resigned);
--
-- and for every kind report_already_sent (once per text; an offer once) and report_rate_limited
-- (five per 24 hours, all kinds together).
--
-- Lock order as in sign_up_for_course and accept_help_offer: the course or request row first, the
-- per-reporter advisory lock second. The row lock makes the count of distinct reporters exact when
-- reports arrive together, and serialises two reports of one offer.
create or replace function public.report_content(p_kind text, p_item_id uuid, p_reason text, p_note text)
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
  v_request public.help_requests;
  v_offer public.help_offers;
  v_offer_state text;
  v_subject_id uuid;
  v_changed_at timestamptz;
  v_snapshot jsonb;
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  if p_kind is null or p_kind not in ('course', 'help_request', 'help_offer') then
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

  if p_kind = 'course' then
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

    v_subject_id := v_course.organiser_id;
    v_changed_at := v_course.content_changed_at;
    v_snapshot := jsonb_build_object('title', v_course.title, 'description', v_course.description)
      || case
           when v_signed_up then jsonb_build_object('meeting_details', v_course.meeting_details)
           else '{}'::jsonb
         end;
  elsif p_kind = 'help_request' then
    -- A request past its 30 days is ignored by every read, so it is not found here either.
    select * into v_request from public.help_requests r where r.id = p_item_id for update;
    if not found or public.help_request_ended_at(v_request) <= now() - interval '30 days' then
      raise exception 'report_not_found';
    end if;

    if v_request.requester_id = v_user_id then
      raise exception 'report_own';
    end if;

    select * into v_offer
    from public.help_offers o
    where o.request_id = p_item_id and o.helper_id = v_user_id;
    if found then
      v_offer_state := public.help_offer_state(v_offer);
    end if;

    -- A helper keeps the request in "my offers" after it closed, expired or went pending, so they
    -- may report it. Once the operator hid the request there is nothing left to decide.
    if not (
      public.help_request_visible_to(v_request, v_user_id)
      or (coalesce(v_offer_state in ('waiting', 'accepted'), false) and v_request.operator_hidden_at is null)
    ) then
      raise exception 'report_not_found';
    end if;

    v_subject_id := v_request.requester_id;
    v_changed_at := v_request.content_changed_at;
    -- The details only for a reporter who can read them now: the rule of get_my_help_offers.
    v_snapshot := jsonb_build_object('description', v_request.description)
      || case
           when coalesce(v_offer_state = 'accepted', false)
             and v_request.operator_hidden_at is null
             and coalesce(public.help_request_ended_at(v_request) > now() - interval '7 days', true)
           then jsonb_build_object('details', v_request.details)
           else '{}'::jsonb
         end;
  else
    -- help_offer. The request row is the lock, as in accept_help_offer and dismiss_help_offer.
    select r.* into v_request
    from public.help_requests r
    where r.requester_id = v_user_id
      and r.id = (select o.request_id from public.help_offers o where o.id = p_item_id)
    for update;
    if not found or public.help_request_ended_at(v_request) <= now() - interval '30 days' then
      raise exception 'report_not_found';
    end if;

    select * into v_offer from public.help_offers o where o.id = p_item_id for update;
    if not found then
      raise exception 'report_not_found';
    end if;

    -- Reporting dismisses the offer, so without this a second click would read "not found".
    if public.content_reported_by('help_offer', p_item_id, v_user_id, null) then
      raise exception 'report_already_sent';
    end if;

    if public.help_offer_state(v_offer) not in ('waiting', 'accepted', 'resigned') then
      raise exception 'report_not_found';
    end if;

    v_subject_id := v_offer.helper_id;
    v_changed_at := null;
    v_snapshot := jsonb_build_object('note', v_offer.note, 'description', v_request.description);
  end if;

  -- Serialises one resident's reports, so parallel requests cannot both pass the checks below.
  perform pg_advisory_xact_lock(hashtextextended('content_report:' || v_user_id::text, 0));

  if public.content_reported_by(p_kind, p_item_id, v_user_id, v_changed_at) then
    raise exception 'report_already_sent';
  end if;

  if (
    select count(*) from public.content_reports r
    where r.reporter_id = v_user_id and r.created_at > now() - interval '24 hours'
  ) >= 5 then
    raise exception 'report_rate_limited';
  end if;

  insert into public.content_reports (reporter_id, subject_id, kind, item_id, reason, note, item_snapshot)
  values (v_user_id, v_subject_id, p_kind, p_item_id, p_reason, v_note, v_snapshot);

  -- A course or a request is hidden until the operator decides, at three distinct residents with
  -- undecided reports. Not while it is protected: restored by the operator, and its text unchanged
  -- since. An offer has one reader, so there is no threshold: the report dismisses it.
  if p_kind = 'course' then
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
  elsif p_kind = 'help_request' then
    if v_request.operator_hidden_at is null
       and v_request.reports_hidden_at is null
       and not coalesce(
         v_request.reports_cleared_at is not null
           and (v_request.content_changed_at is null or v_request.content_changed_at <= v_request.reports_cleared_at),
         false
       )
       and (
         select count(distinct r.reporter_id) from public.content_reports r
         where r.kind = 'help_request' and r.item_id = p_item_id and r.decision is null
       ) >= 3 then
      update public.help_requests set reports_hidden_at = clock_timestamp() where id = p_item_id;
    end if;
  else
    update public.help_offers set dismissed_at = now() where id = p_item_id and dismissed_at is null;
  end if;

  perform public.purge_content_reports();
end;
$$;

-- ---------------------------------------------------------------------------
-- Operator functions (SQL editor, as postgres; no client may execute them)
-- ---------------------------------------------------------------------------

-- Every stored report, undecided first, with the item as it is now. The result columns are those
-- of 20261129120000; what they carry depends on the kind:
--
--   course        current_title, current_description, current_meeting_details as before;
--   help_request  current_description is the description, current_meeting_details the details,
--                 current_title is null;
--   help_offer    current_description is the helper's note; the other two are null.
--
-- `item_state` is deleted, operator_hidden, reports_pending, removed (an offer the operator
-- removed) or visible (not under moderation; a course or request may still be closed or expired,
-- and a reported offer is dismissed). `changed_since_report`: the item's text changed after this
-- report, so `item_snapshot` is what the reporter saw and the current_* columns are not. An offer
-- that was reported cannot change.
create or replace function public.operator_list_content_reports()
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

  -- Each join is bound to its kind, so at most one of c, h and o is present in a row.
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
      when c.id is null and h.id is null and o.id is null then 'deleted'
      when coalesce(c.operator_hidden_at, h.operator_hidden_at) is not null then 'operator_hidden'
      when coalesce(c.reports_hidden_at, h.reports_hidden_at) is not null then 'reports_pending'
      when o.operator_removed_at is not null then 'removed'
      else 'visible'
    end,
    coalesce(coalesce(c.content_changed_at, h.content_changed_at) > r.created_at, false),
    c.title,
    case r.kind when 'course' then c.description when 'help_request' then h.description else o.note end,
    case r.kind when 'course' then c.meeting_details when 'help_request' then h.details end,
    r.reporter_id,
    r.subject_id
  from public.content_reports r
  left join public.courses c on r.kind = 'course' and c.id = r.item_id
  left join public.help_requests h on r.kind = 'help_request' and h.id = r.item_id
  left join public.help_offers o on r.kind = 'help_offer' and o.id = r.item_id
  order by (r.decision is null) desc, r.created_at, r.id;
end;
$$;

-- Everything under moderation, of every kind, including an item with no report left (its
-- reporters unregistered, or the operator acted with no report): one row per course or request
-- that is pending or hidden by the operator, and per offer the operator removed.
--
--   state                reports_pending, operator_hidden or, for an offer, removed;
--   edited_since_hidden  the author changed the text after the item was hidden (never an offer);
--   title, description, details
--                        the current texts: a course's title, description and meeting details; a
--                        request's description and details; an offer's note as `description`.
--
-- operator_list_moderated_courses stays as it is, with its count of active sign-ups.
create function public.operator_list_moderated_content()
returns table (
  kind text,
  item_id uuid,
  state text,
  operator_reason text,
  hidden_at timestamptz,
  edited_since_hidden boolean,
  undecided_reports integer,
  title text,
  description text,
  details text
)
language sql
stable
security invoker
set search_path = ''
as $$
  select
    m.kind,
    m.item_id,
    m.state,
    m.operator_reason,
    m.hidden_at,
    coalesce(m.content_changed_at > m.hidden_at, false),
    (
      select count(*)::integer from public.content_reports r
      where r.kind = m.kind and r.item_id = m.item_id and r.decision is null
    ),
    m.title,
    m.description,
    m.details
  from (
    select
      'course'::text as kind,
      c.id as item_id,
      case when c.operator_hidden_at is not null then 'operator_hidden' else 'reports_pending' end as state,
      c.operator_hidden_reason as operator_reason,
      coalesce(c.operator_hidden_at, c.reports_hidden_at) as hidden_at,
      c.content_changed_at,
      c.title,
      c.description,
      c.meeting_details as details
    from public.courses c
    where c.operator_hidden_at is not null or c.reports_hidden_at is not null
    union all
    select
      'help_request',
      h.id,
      case when h.operator_hidden_at is not null then 'operator_hidden' else 'reports_pending' end,
      h.operator_hidden_reason,
      coalesce(h.operator_hidden_at, h.reports_hidden_at),
      h.content_changed_at,
      null,
      h.description,
      h.details
    from public.help_requests h
    where h.operator_hidden_at is not null or h.reports_hidden_at is not null
    union all
    select
      'help_offer',
      o.id,
      'removed',
      o.operator_removed_reason,
      o.operator_removed_at,
      null,
      null,
      o.note,
      null
    from public.help_offers o
    where o.operator_removed_at is not null
  ) m
  order by m.hidden_at, m.item_id
$$;

-- Validates what both decisions share: the kind, the item id and the operator's note.
create or replace function public.content_decision_check(p_kind text, p_item_id uuid, p_note text)
returns void
language plpgsql
immutable
security invoker
set search_path = ''
as $$
begin
  if p_kind is null or p_kind not in ('course', 'help_request', 'help_offer') then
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
-- For the kind `help_offer`, `p_item_id` is the offer's id and hiding means removing it: the
-- helper reads it as removed, with the reason, and cannot offer on that request again. The
-- person's other offers are not touched.
--
-- Returns what happened, and raises the same word as a notice: `hidden`; `item_deleted` when the
-- item no longer exists (its reports are decided and the event is appended all the same);
-- `nothing_to_decide` when it does not exist and has no undecided report (nothing is written).
create or replace function public.operator_hide_content(p_kind text, p_item_id uuid, p_reason text, p_note text)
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

  if p_kind = 'course' then
    update public.courses
    set operator_hidden_at = clock_timestamp(),
        operator_hidden_reason = p_reason,
        reports_hidden_at = null
    where id = p_item_id;
    v_exists := found;
  elsif p_kind = 'help_request' then
    update public.help_requests
    set operator_hidden_at = clock_timestamp(),
        operator_hidden_reason = p_reason,
        reports_hidden_at = null
    where id = p_item_id;
    v_exists := found;
  else
    update public.help_offers
    set operator_removed_at = clock_timestamp(),
        operator_removed_reason = p_reason
    where id = p_item_id;
    v_exists := found;
  end if;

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

-- Restores an item, marks its undecided reports dismissed and appends a `restore` event.
--
--   course, help_request  clears both hidden states and protects the item from hiding by reports
--                         until its text changes. On a visible item with one or two reports it
--                         dismisses them and protects the item.
--   help_offer            clears the operator's removal. `dismissed_at` stays as it is: an offer
--                         the person asking reported or dismissed remains dismissed for them, and
--                         one the operator removed with no report returns to its earlier state.
--
-- Returns what happened, and raises the same word as a notice: `restored`; `item_deleted` when the
-- item no longer exists (its reports are decided and the event is appended); `nothing_to_decide`
-- when nothing is hidden or removed and no report is undecided (nothing is written).
create or replace function public.operator_restore_content(p_kind text, p_item_id uuid, p_note text)
returns text
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_course public.courses;
  v_request public.help_requests;
  v_offer public.help_offers;
  v_exists boolean;
  v_hidden boolean;
  v_decided integer;
begin
  perform public.content_decision_check(p_kind, p_item_id, p_note);

  if p_kind = 'course' then
    select * into v_course from public.courses c where c.id = p_item_id for update;
    v_exists := found;
    v_hidden := coalesce(v_course.operator_hidden_at is not null or v_course.reports_hidden_at is not null, false);
  elsif p_kind = 'help_request' then
    select * into v_request from public.help_requests r where r.id = p_item_id for update;
    v_exists := found;
    v_hidden := coalesce(v_request.operator_hidden_at is not null or v_request.reports_hidden_at is not null, false);
  else
    select * into v_offer from public.help_offers o where o.id = p_item_id for update;
    v_exists := found;
    v_hidden := coalesce(v_offer.operator_removed_at is not null, false);
  end if;

  update public.content_reports
  set decision = 'dismissed', decided_at = clock_timestamp()
  where kind = p_kind and item_id = p_item_id and decision is null;
  get diagnostics v_decided = row_count;

  if v_decided = 0 and not v_hidden then
    raise notice 'nothing_to_decide';
    return 'nothing_to_decide';
  end if;

  insert into public.content_moderation_events (kind, item_id, action, reason, note)
  values (p_kind, p_item_id, 'restore', null, btrim(p_note));

  if not v_exists then
    raise notice 'item_deleted';
    return 'item_deleted';
  end if;

  if p_kind = 'course' then
    update public.courses
    set operator_hidden_at = null,
        operator_hidden_reason = null,
        reports_hidden_at = null,
        reports_cleared_at = clock_timestamp()
    where id = p_item_id;
  elsif p_kind = 'help_request' then
    update public.help_requests
    set operator_hidden_at = null,
        operator_hidden_reason = null,
        reports_hidden_at = null,
        reports_cleared_at = clock_timestamp()
    where id = p_item_id;
  else
    update public.help_offers
    set operator_removed_at = null,
        operator_removed_reason = null
    where id = p_item_id;
  end if;

  raise notice 'restored';
  return 'restored';
end;
$$;

-- ---------------------------------------------------------------------------
-- Owners and privileges
-- ---------------------------------------------------------------------------

-- The replaced functions keep their owner and grants. The new list would otherwise be executable
-- by anon and authenticated, as every new function is on Supabase, and would show any signed-in
-- resident the texts under moderation over /rest/v1/rpc.
alter function public.operator_list_moderated_content() owner to postgres;
revoke execute on function public.operator_list_moderated_content() from public, anon, authenticated;
