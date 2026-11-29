-- Neighbour help requests (roadmap S-24, FR-024).
--
-- A resident asks for help tied to one skill, with a short description, for 14 days. Only eligible
-- neighbours who declared that skill, in the same 2 km square or the eight around it, see the
-- request, with no name and no contact. A neighbour offers help, optionally with a note. The person
-- asking sees of each offer the skill level, the account age as a band and the note, accepts the
-- offers they choose, and only accepted helpers read the details (place, time, contact).
--
--   * Both tables grant nothing to clients, as with courses (20261021120000): every read and write
--     goes through the security-definer functions below. No function returns `requester_id` or
--     `helper_id`. An offer has its own id, so the person asking has a handle to accept it without
--     learning an account id that would let them recognise the same helper on another request.
--   * Who sees a request is the course rule plus one condition and minus one: the viewer holds the
--     request's skill, and a pause hides nothing. `help_request_hidden_reason` and
--     `help_request_visible_to` are the one definition. The person asking need not hold the skill.
--   * A paused resident is still left out of the map's count, so in a square with exactly five
--     people a pause can hide the square and the request with it (`square_hidden`).
--   * The state of an offer is derived from four timestamps, always in this order: removed,
--     dismissed, withdrawn (before acceptance), resigned (after it), accepted, waiting
--     (`help_offer_state`). Taking an acceptance back is a dismissal. A helper who withdrew or
--     resigned may offer again; a dismissed or removed one may not.
--   * A request has ended once `least(closed_at, expires_at)` is in the past. Three clocks hang on
--     that moment: neighbours stop seeing the request at once; accepted helpers read the details
--     for 7 more days; after 30 days every read ignores the request and the next purge deletes it
--     with its offers. There are no scheduled jobs, so the purge runs with the reads and with each
--     new request.
--   * The description and the offer note refuse a phone number or an email address, as course
--     texts do. The details may hold them: they are the hand-over of contact. The text rule moves
--     to `check_resident_text`, and `check_course_text` delegates with its signature unchanged.
--   * Limits: 3 open requests per resident, one renewal of 14 days per request, 10 offers per
--     helper per rolling 24 hours (a withdrawn offer keeps its row, so it still counts).
--   * The moderation columns of `courses` (20261129120000) exist here from the start and stay null
--     until the next migration teaches `report_content` and the operator functions the kinds
--     `help_request` and `help_offer`. The read functions already return their moderation columns.
--   * A new consent version for the `/prywatnosc` wording that describes requests and offers.
--
-- Expand only: two tables, new functions, one replaced function body with an unchanged signature,
-- and one consent version row. No version is retired. The app starts sending the new version in a
-- later change, so this migration must be on a database before that code talks to it.
--
-- The exception codes raised here are permanent once this migration reaches staging.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.help_requests (
  id uuid primary key default gen_random_uuid(),
  requester_id uuid not null references public.profiles (user_id) on delete cascade,
  -- The requester need not hold the skill, so this references the taxonomy only.
  skill_slug text not null references public.skills (slug),
  description text not null,
  details text,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  renewed_at timestamptz,
  closed_at timestamptz,
  content_changed_at timestamptz,
  reports_hidden_at timestamptz,
  reports_cleared_at timestamptz,
  operator_hidden_at timestamptz,
  operator_hidden_reason text
    check (operator_hidden_reason in ('paid_or_advert', 'personal_data', 'offensive', 'unsafe', 'misleading', 'other')),
  constraint help_requests_operator_hidden_complete
    check ((operator_hidden_at is null) = (operator_hidden_reason is null))
);

comment on table public.help_requests is
  'Requests for help tied to one skill. Read and written only through the help RPCs; erased 30 days after the request ended.';
comment on column public.help_requests.details is
  'Place, time and contact. Read only by helpers whose offer was accepted, until 7 days after the request ended.';
comment on column public.help_requests.content_changed_at is
  'When the description or the details last changed through update_help_request. Null: never.';
comment on column public.help_requests.reports_hidden_at is
  'Set when the third resident reported the request: hidden until the operator decides.';
comment on column public.help_requests.reports_cleared_at is
  'When the operator last restored the request. Reports do not hide it again until its text changes.';
comment on column public.help_requests.operator_hidden_at is
  'Set when the operator hid the request. Only operator_restore_content clears it.';

create index help_requests_requester_id_idx on public.help_requests (requester_id);
create index help_requests_skill_slug_idx on public.help_requests (skill_slug);
-- For the purge.
create index help_requests_expires_at_idx on public.help_requests (expires_at);
create index help_requests_closed_at_idx on public.help_requests (closed_at) where closed_at is not null;

create table public.help_offers (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.help_requests (id) on delete cascade,
  helper_id uuid not null references public.profiles (user_id) on delete cascade,
  note text,
  offered_at timestamptz not null default now(),
  withdrawn_at timestamptz,
  accepted_at timestamptz,
  dismissed_at timestamptz,
  operator_removed_at timestamptz,
  operator_removed_reason text
    check (operator_removed_reason in ('paid_or_advert', 'personal_data', 'offensive', 'unsafe', 'misleading', 'other')),
  constraint help_offers_request_helper_key unique (request_id, helper_id),
  constraint help_offers_operator_removed_complete
    check ((operator_removed_at is null) = (operator_removed_reason is null))
);

comment on table public.help_offers is
  'Offers of help on a request. The state is derived from the timestamps by help_offer_state. Read and written only through the help RPCs.';

create index help_offers_helper_id_offered_at_idx on public.help_offers (helper_id, offered_at);

-- RLS on with no policies, and no client privileges (audit F-12): only the RPCs read these.
alter table public.help_requests enable row level security;
alter table public.help_offers enable row level security;
revoke all on public.help_requests, public.help_offers from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Text rule
-- ---------------------------------------------------------------------------

-- check_course_text from 20261021120000 with one more argument: with p_allow_contact true, the
-- phone and email test is skipped. Everything else is the same rule, also kept in
-- src/lib/course-text.ts for the forms; change both together.
create function public.check_resident_text(
  p_text text,
  p_min integer,
  p_max integer,
  p_field text,
  p_allow_contact boolean
)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_text text := btrim(regexp_replace(
    coalesce(p_text, ''),
    '[[:space:][:cntrl:] ­͏؜ᅟᅠ ឴឵᠋-᠏ -‏ -  -⁯　ㅤ︀-️﻿ﾠ]+',
    ' ',
    'g'
  ));
begin
  if v_text = '' and p_min = 0 then
    return null;
  end if;

  if char_length(v_text) < p_min or char_length(v_text) > p_max then
    raise exception '%_invalid', p_field;
  end if;

  if not coalesce(p_allow_contact, false)
     and (v_text ~ '[0-9]([ -]?[0-9]){8,}' or v_text ~ '[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+') then
    raise exception '%_contact', p_field;
  end if;

  return v_text;
end;
$$;

-- The same signature, owner and grants as before; the rule itself now lives above. A fifth
-- argument with a default would have created an overload instead.
create or replace function public.check_course_text(p_text text, p_min integer, p_max integer, p_field text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
begin
  return public.check_resident_text(p_text, p_min, p_max, p_field, false);
end;
$$;

-- ---------------------------------------------------------------------------
-- Helpers (internal: no client may execute them)
-- ---------------------------------------------------------------------------

-- The moment a request ended, or null while it is open: the earlier of closing and expiry, once
-- that moment has passed. Renewing an expired request moves expires_at forward, and this with it.
create function public.help_request_ended_at(p_request public.help_requests)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select case
    when least(p_request.closed_at, p_request.expires_at) <= now()
    then least(p_request.closed_at, p_request.expires_at)
  end
$$;

-- Why a request is hidden from every neighbour, or null when eligible neighbours who hold its
-- skill can see it. Checked in this order: operator_hidden, reports_pending, closed, expired,
-- no_location, recent_move (the requester's), square_hidden (not in today's all-skills snapshot).
-- No `paused` and no `skill_removed`: a pause hides nothing here, and the requester need not hold
-- the skill. The caller refreshes the snapshot first (ensure_skills_density_fresh).
create function public.help_request_hidden_reason(p_request public.help_requests)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when p_request.operator_hidden_at is not null then 'operator_hidden'
    when p_request.reports_hidden_at is not null then 'reports_pending'
    when p_request.closed_at is not null then 'closed'
    when p_request.expires_at <= now() then 'expired'
    when p.location is null then 'no_location'
    when p.location_changed_at > now() - interval '7 days' then 'recent_move'
    when not exists (
      select 1
      from public.density_square(p.location) q
      join public.skills_density_cells c on c.category = '' and c.sx = q.sx and c.sy = q.sy
    ) then 'square_hidden'
  end
  from public.profiles p
  where p.user_id = p_request.requester_id
$$;

-- The visibility rule: the viewer is not the requester, the request is not hidden, the viewer is
-- eligible and holds the request's skill, and the request's square is at most one square from the
-- viewer's in both axes.
create function public.help_request_visible_to(p_request public.help_requests, p_viewer uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_request.requester_id <> p_viewer
    and public.help_request_hidden_reason(p_request) is null
    and public.course_resident_eligible(p_viewer) = 'ok'
    and exists (
      select 1 from public.profile_skills s
      where s.user_id = p_viewer and s.skill_slug = p_request.skill_slug
    )
    and exists (
      select 1
      from public.profiles o
      cross join lateral public.density_square(o.location) oq
      join public.profiles v on v.user_id = p_viewer
      cross join lateral public.density_square(v.location) vq
      where o.user_id = p_request.requester_id
        and abs(oq.sx - vq.sx) <= 1
        and abs(oq.sy - vq.sy) <= 1
    )
$$;

-- Open requests of a resident (the 3-request limit): not closed and not expired. Moderation does
-- not matter, so a hidden request still takes a place.
create function public.help_open_count(p_requester uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::integer
  from public.help_requests r
  where r.requester_id = p_requester
    and r.closed_at is null
    and r.expires_at > now()
$$;

-- The state of an offer. The order matters: every function derives it here and nowhere else.
create function public.help_offer_state(p_offer public.help_offers)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_offer.operator_removed_at is not null then 'removed'
    when p_offer.dismissed_at is not null then 'dismissed'
    when p_offer.withdrawn_at is not null and p_offer.accepted_at is null then 'withdrawn'
    when p_offer.withdrawn_at is not null then 'resigned'
    when p_offer.accepted_at is not null then 'accepted'
    else 'waiting'
  end
$$;

-- Erases requests that ended more than 30 days ago; their offers cascade. Called by the list
-- functions and by create_help_request, since the database has no scheduled jobs. Written as two
-- comparisons so each can use its index; `least` ignores a null, so the meaning is the same.
create function public.purge_help_requests()
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  delete from public.help_requests r
  where r.closed_at < now() - interval '30 days'
     or r.expires_at < now() - interval '30 days'
$$;

-- ---------------------------------------------------------------------------
-- RPCs of the person asking
-- ---------------------------------------------------------------------------

-- Raises, in this order: not_authenticated, help_<eligibility> (help_no_location,
-- help_recent_move, help_too_new, help_unconfirmed, help_no_consent), help_skill_unknown,
-- help_description_invalid, help_description_contact, help_details_invalid, help_limit_reached.
create function public.create_help_request(p_skill_slug text, p_description text, p_details text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_eligible text;
  v_description text;
  v_details text;
  v_id uuid;
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  v_eligible := public.course_resident_eligible(v_user_id);
  if v_eligible <> 'ok' then
    raise exception 'help_%', v_eligible;
  end if;

  if p_skill_slug is null or not exists (select 1 from public.skills s where s.slug = p_skill_slug) then
    raise exception 'help_skill_unknown';
  end if;

  v_description := public.check_resident_text(p_description, 20, 500, 'help_description', false);
  v_details := public.check_resident_text(p_details, 0, 500, 'help_details', true);

  -- Serialises one resident's requests, so two parallel calls cannot both pass the count.
  perform pg_advisory_xact_lock(hashtextextended('help_open:' || v_user_id::text, 0));

  if public.help_open_count(v_user_id) >= 3 then
    raise exception 'help_limit_reached';
  end if;

  insert into public.help_requests (requester_id, skill_slug, description, details, expires_at)
  values (v_user_id, p_skill_slug, v_description, v_details, now() + interval '14 days')
  returning id into v_id;

  perform public.purge_help_requests();

  return v_id;
end;
$$;

-- The skill is fixed. Raises help_not_found unless the request is the caller's own and has not
-- ended, then the text codes, then help_details_required when the details would be emptied while
-- an accepted helper relies on them. `content_changed_at` is stamped only when the normalised
-- description or details differ from the stored ones.
create function public.update_help_request(p_id uuid, p_description text, p_details text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_request public.help_requests;
  v_description text;
  v_details text;
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  select * into v_request
  from public.help_requests r
  where r.id = p_id and r.requester_id = v_user_id
  for update;
  if not found or public.help_request_ended_at(v_request) is not null then
    raise exception 'help_not_found';
  end if;

  v_description := public.check_resident_text(p_description, 20, 500, 'help_description', false);
  v_details := public.check_resident_text(p_details, 0, 500, 'help_details', true);

  if v_details is null and exists (
    select 1 from public.help_offers o
    where o.request_id = p_id and public.help_offer_state(o) = 'accepted'
  ) then
    raise exception 'help_details_required';
  end if;

  update public.help_requests
  set description = v_description,
      details = v_details,
      content_changed_at = case
        when v_description is distinct from v_request.description
          or v_details is distinct from v_request.details
        then clock_timestamp()
        else content_changed_at
      end
  where id = p_id;
end;
$$;

-- One renewal per request: 14 more days from the current end, or from now when it has already
-- expired, so a renewal clicked early is not wasted. Renewing an expired request counts against
-- the 3-request limit. Raises help_not_found, help_closed, help_already_renewed,
-- help_limit_reached. Lock order: the request row first, the advisory lock second.
create function public.renew_help_request(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_request public.help_requests;
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  select * into v_request
  from public.help_requests r
  where r.id = p_id and r.requester_id = v_user_id
  for update;
  if not found or public.help_request_ended_at(v_request) <= now() - interval '30 days' then
    raise exception 'help_not_found';
  end if;

  if v_request.closed_at is not null then
    raise exception 'help_closed';
  end if;

  if v_request.renewed_at is not null then
    raise exception 'help_already_renewed';
  end if;

  if v_request.expires_at <= now() then
    perform pg_advisory_xact_lock(hashtextextended('help_open:' || v_user_id::text, 0));

    if public.help_open_count(v_user_id) >= 3 then
      raise exception 'help_limit_reached';
    end if;
  end if;

  update public.help_requests
  set expires_at = greatest(expires_at, now()) + interval '14 days',
      renewed_at = now()
  where id = p_id;
end;
$$;

-- Closing is final: neighbours stop seeing the request at once and it cannot be reopened.
-- help_not_found when it is not the caller's or has already ended.
create function public.close_help_request(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_request public.help_requests;
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  select * into v_request
  from public.help_requests r
  where r.id = p_id and r.requester_id = v_user_id
  for update;
  if not found or public.help_request_ended_at(v_request) is not null then
    raise exception 'help_not_found';
  end if;

  update public.help_requests set closed_at = now() where id = p_id;
end;
$$;

-- Hard delete of the caller's request in any state; its offers cascade.
create function public.delete_help_request(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  delete from public.help_requests r where r.id = p_id and r.requester_id = v_user_id;
  if not found then
    raise exception 'help_not_found';
  end if;
end;
$$;

-- The caller's requests, newest first, until 30 days after each one ended. Dates are on the Warsaw
-- calendar.
--   expires_on          the last day the request is open;
--   erase_on            the day it is erased, once it has ended;
--   hidden_reason       help_request_hidden_reason;
--   moderation_reasons  while reports_pending: the distinct reasons of undecided reports; while
--                       operator_hidden: the operator's reason; otherwise null;
--   awaiting_review     operator-hidden, and the text changed since;
--   waiting_count, accepted_count  offers in those two states.
-- Never a note of a report, a reporter or a count of reports.
create function public.get_my_help_requests()
returns table (
  id uuid,
  skill_slug text,
  category_slug text,
  description text,
  details text,
  expires_on date,
  renewed boolean,
  is_closed boolean,
  is_expired boolean,
  erase_on date,
  hidden_reason text,
  moderation_reasons text[],
  awaiting_review boolean,
  waiting_count integer,
  accepted_count integer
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

  perform public.purge_help_requests();
  perform public.ensure_skills_density_fresh(null);

  return query
  select
    r.id,
    r.skill_slug,
    s.category_slug,
    r.description,
    r.details,
    (r.expires_at at time zone 'Europe/Warsaw')::date,
    r.renewed_at is not null,
    r.closed_at is not null,
    r.expires_at <= now(),
    ((public.help_request_ended_at(r) + interval '30 days') at time zone 'Europe/Warsaw')::date,
    public.help_request_hidden_reason(r),
    case
      when r.operator_hidden_at is not null then array[r.operator_hidden_reason]
      when r.reports_hidden_at is not null then coalesce(
        (
          select array_agg(distinct cr.reason order by cr.reason)
          from public.content_reports cr
          where cr.kind = 'help_request' and cr.item_id = r.id and cr.decision is null
        ),
        '{}'::text[]
      )
    end,
    r.operator_hidden_at is not null and coalesce(r.content_changed_at > r.operator_hidden_at, false),
    (
      select count(*)::integer from public.help_offers o
      where o.request_id = r.id and public.help_offer_state(o) = 'waiting'
    ),
    (
      select count(*)::integer from public.help_offers o
      where o.request_id = r.id and public.help_offer_state(o) = 'accepted'
    )
  from public.help_requests r
  join public.skills s on s.slug = r.skill_slug
  where r.requester_id = v_user_id
    and coalesce(public.help_request_ended_at(r) > now() - interval '30 days', true)
  order by r.created_at desc, r.id;
end;
$$;

-- The offers on the caller's requests that the caller can still act on: waiting, accepted and
-- resigned. Of the helper it gives the current level of the request's skill (null when the skill
-- has no levels or the helper no longer holds it), the account age as a band (under_3_months,
-- under_1_year, over_1_year) and the note. Never an account id, a square or a date.
-- Ordered by request, accepted first, then by the time of the offer.
create function public.get_my_help_request_offers()
returns table (
  offer_id uuid,
  request_id uuid,
  state text,
  skill_level smallint,
  account_age text,
  note text,
  reported boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  return query
  select
    o.id,
    o.request_id,
    st.state,
    (
      select ps.level from public.profile_skills ps
      where ps.user_id = o.helper_id and ps.skill_slug = r.skill_slug
    ),
    case
      when u.created_at > now() - interval '3 months' then 'under_3_months'
      when u.created_at > now() - interval '1 year' then 'under_1_year'
      else 'over_1_year'
    end,
    o.note,
    public.content_reported_by('help_offer', o.id, v_user_id, null)
  from public.help_offers o
  join public.help_requests r on r.id = o.request_id
  join auth.users u on u.id = o.helper_id
  cross join lateral (select public.help_offer_state(o) as state) st
  where r.requester_id = v_user_id
    and coalesce(public.help_request_ended_at(r) > now() - interval '30 days', true)
    and st.state in ('waiting', 'accepted', 'resigned')
  order by o.request_id, (st.state = 'accepted') desc, o.offered_at, o.id;
end;
$$;

-- Accepting hands the details to this helper. Raises help_offer_not_found unless the offer is on
-- the caller's request and waiting, help_not_open when the request has ended or the operator hid
-- it, help_details_required when there is nothing to hand over. A request with reports pending can
-- still accept, so a false report does not break up help being arranged.
create function public.accept_help_offer(p_offer_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_request public.help_requests;
  v_offer public.help_offers;
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  select r.* into v_request
  from public.help_requests r
  where r.requester_id = v_user_id
    and r.id = (select o.request_id from public.help_offers o where o.id = p_offer_id)
  for update;
  if not found then
    raise exception 'help_offer_not_found';
  end if;

  select * into v_offer from public.help_offers o where o.id = p_offer_id for update;
  if not found or public.help_offer_state(v_offer) <> 'waiting' then
    raise exception 'help_offer_not_found';
  end if;

  if public.help_request_ended_at(v_request) is not null or v_request.operator_hidden_at is not null then
    raise exception 'help_not_open';
  end if;

  if v_request.details is null then
    raise exception 'help_details_required';
  end if;

  update public.help_offers set accepted_at = now() where id = p_offer_id;
end;
$$;

-- "No, thank you" for a waiting or resigned offer, and taking an acceptance back for an accepted
-- one: the helper stops reading the details and cannot offer on this request again.
-- help_offer_not_found unless the offer is on the caller's request and in one of those states.
create function public.dismiss_help_offer(p_offer_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_offer public.help_offers;
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  perform 1
  from public.help_requests r
  where r.requester_id = v_user_id
    and r.id = (select o.request_id from public.help_offers o where o.id = p_offer_id)
  for update;
  if not found then
    raise exception 'help_offer_not_found';
  end if;

  select * into v_offer from public.help_offers o where o.id = p_offer_id for update;
  if not found or public.help_offer_state(v_offer) not in ('waiting', 'accepted', 'resigned') then
    raise exception 'help_offer_not_found';
  end if;

  update public.help_offers set dismissed_at = now() where id = p_offer_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- RPCs of the helper
-- ---------------------------------------------------------------------------

-- Open requests around the caller for skills the caller holds. No requester, no details, no count
-- of offers and no creation date. `offer_state` is the state of the caller's own offer, or null.
-- Ordered by square, then the end of the request, then id, so every reader sees the same order.
create function public.get_nearby_help_requests()
returns table (
  id uuid,
  skill_slug text,
  category_slug text,
  description text,
  cell jsonb,
  expires_on date,
  offer_state text,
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

  perform public.purge_help_requests();
  perform public.ensure_skills_density_fresh(null);

  -- Same answer as help_request_visible_to for an ineligible viewer, without a call per request.
  if public.course_resident_eligible(v_user_id) <> 'ok' then
    return;
  end if;

  select q.sx, q.sy into v_sx, v_sy
  from public.profiles v
  cross join lateral public.density_square(v.location) q
  where v.user_id = v_user_id;

  return query
  select
    r.id,
    r.skill_slug,
    s.category_slug,
    r.description,
    public.density_block_geojson(q.sx, q.sy, 1),
    (r.expires_at at time zone 'Europe/Warsaw')::date,
    (
      select public.help_offer_state(o) from public.help_offers o
      where o.request_id = r.id and o.helper_id = v_user_id
    ),
    public.content_reported_by('help_request', r.id, v_user_id, r.content_changed_at)
  from public.help_requests r
  join public.skills s on s.slug = r.skill_slug
  join public.profiles p on p.user_id = r.requester_id
  cross join lateral public.density_square(p.location) q
  -- Cheap pre-filters narrow the candidates to open requests in the viewer's 3×3 block for skills
  -- the viewer holds; help_request_visible_to stays the single rule that decides.
  where r.closed_at is null
    and r.expires_at > now()
    and r.requester_id <> v_user_id
    and q.sx between v_sx - 1 and v_sx + 1
    and q.sy between v_sy - 1 and v_sy + 1
    and exists (
      select 1 from public.profile_skills ps
      where ps.user_id = v_user_id and ps.skill_slug = r.skill_slug
    )
    and public.help_request_visible_to(r, v_user_id)
  order by q.sx, q.sy, r.expires_at, r.id;
end;
$$;

-- Offers help on a request the caller sees. Raises, in this order: not_authenticated,
-- offer_note_invalid, offer_note_contact, help_not_found, help_own, help_not_found (not visible to
-- the caller), help_already_offered (a waiting or accepted offer), help_offer_closed (dismissed by
-- the person asking or removed by the operator), help_offer_rate_limited (ten per 24 hours).
-- A helper who withdrew or resigned offers again on the same row, which becomes waiting.
--
-- Lock order as in sign_up_for_course: the request row first, the per-helper advisory lock second.
create function public.offer_help(p_request_id uuid, p_note text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_note text;
  v_request public.help_requests;
  v_offer public.help_offers;
  v_state text;
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  v_note := public.check_resident_text(p_note, 0, 200, 'offer_note', false);

  perform public.ensure_skills_density_fresh(null);

  select * into v_request from public.help_requests r where r.id = p_request_id for update;
  if not found then
    raise exception 'help_not_found';
  end if;

  if v_request.requester_id = v_user_id then
    raise exception 'help_own';
  end if;

  if not public.help_request_visible_to(v_request, v_user_id) then
    raise exception 'help_not_found';
  end if;

  -- Serialises one helper's offers, so parallel calls cannot both pass the count below.
  perform pg_advisory_xact_lock(hashtextextended('help_offer:' || v_user_id::text, 0));

  select * into v_offer
  from public.help_offers o
  where o.request_id = p_request_id and o.helper_id = v_user_id
  for update;
  if found then
    v_state := public.help_offer_state(v_offer);
    if v_state in ('waiting', 'accepted') then
      raise exception 'help_already_offered';
    end if;
    if v_state in ('dismissed', 'removed') then
      raise exception 'help_offer_closed';
    end if;
  end if;

  -- A withdrawn offer keeps its row, so it still counts.
  if (
    select count(*) from public.help_offers o
    where o.helper_id = v_user_id and o.offered_at > now() - interval '24 hours'
  ) >= 10 then
    raise exception 'help_offer_rate_limited';
  end if;

  insert into public.help_offers (request_id, helper_id, note, offered_at)
  values (p_request_id, v_user_id, v_note, now())
  on conflict (request_id, helper_id) do update
  set note = excluded.note,
      offered_at = excluded.offered_at,
      withdrawn_at = null,
      accepted_at = null;
end;
$$;

-- Withdraws a waiting offer or resigns from an accepted one, also after the request ended. The
-- row stays, so the person asking sees a resignation and the daily limit still counts the offer.
create function public.withdraw_help_offer(p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  update public.help_offers o
  set withdrawn_at = now()
  where o.request_id = p_request_id
    and o.helper_id = v_user_id
    and o.withdrawn_at is null
    and o.dismissed_at is null
    and o.operator_removed_at is null;

  if not found then
    raise exception 'help_offer_not_found';
  end if;
end;
$$;

-- The caller's offers, newest first, until 30 days after each request ended. An offer withdrawn
-- before acceptance is left out; a resignation stays, so the helper sees what they did.
--   state           waiting, accepted, resigned, dismissed or removed;
--   details         the hand-over text: only for an accepted offer, while the operator has not
--                   hidden the request and 7 days have not passed since it ended;
--   details_until   the last day the details are shown, while they are;
--   moderation      operator_hidden, reports_pending or null, read from the request's columns;
--   removed_reason  the operator's reason for a removed offer;
--   reported        the caller reported the current text of the request.
-- No requester and no square: a square would follow the requester's current location past the
-- 7-day rule and below k = 5.
create function public.get_my_help_offers()
returns table (
  request_id uuid,
  skill_slug text,
  category_slug text,
  description text,
  note text,
  state text,
  request_ended boolean,
  details text,
  details_until date,
  moderation text,
  removed_reason text,
  reported boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  return query
  select
    r.id,
    r.skill_slug,
    s.category_slug,
    r.description,
    o.note,
    st.state,
    e.ended_at is not null,
    case when d.readable then r.details end,
    case
      when d.readable and r.details is not null
      then ((least(r.closed_at, r.expires_at) + interval '7 days') at time zone 'Europe/Warsaw')::date
    end,
    case
      when r.operator_hidden_at is not null then 'operator_hidden'
      when r.reports_hidden_at is not null then 'reports_pending'
    end,
    case when st.state = 'removed' then o.operator_removed_reason end,
    public.content_reported_by('help_request', r.id, v_user_id, r.content_changed_at)
  from public.help_offers o
  join public.help_requests r on r.id = o.request_id
  join public.skills s on s.slug = r.skill_slug
  cross join lateral (select public.help_offer_state(o) as state) st
  cross join lateral (select public.help_request_ended_at(r) as ended_at) e
  cross join lateral (
    select st.state = 'accepted'
      and r.operator_hidden_at is null
      and coalesce(e.ended_at > now() - interval '7 days', true) as readable
  ) d
  where o.helper_id = v_user_id
    and st.state <> 'withdrawn'
    and coalesce(e.ended_at > now() - interval '30 days', true)
  order by o.offered_at desc, r.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Consent version
-- ---------------------------------------------------------------------------

insert into public.consent_versions (version) values ('2026-11-30');

-- ---------------------------------------------------------------------------
-- Owners and privileges
-- ---------------------------------------------------------------------------

alter function public.check_resident_text(text, integer, integer, text, boolean) owner to postgres;
alter function public.help_request_ended_at(public.help_requests) owner to postgres;
alter function public.help_request_hidden_reason(public.help_requests) owner to postgres;
alter function public.help_request_visible_to(public.help_requests, uuid) owner to postgres;
alter function public.help_open_count(uuid) owner to postgres;
alter function public.help_offer_state(public.help_offers) owner to postgres;
alter function public.purge_help_requests() owner to postgres;
alter function public.create_help_request(text, text, text) owner to postgres;
alter function public.update_help_request(uuid, text, text) owner to postgres;
alter function public.renew_help_request(uuid) owner to postgres;
alter function public.close_help_request(uuid) owner to postgres;
alter function public.delete_help_request(uuid) owner to postgres;
alter function public.get_my_help_requests() owner to postgres;
alter function public.get_my_help_request_offers() owner to postgres;
alter function public.accept_help_offer(uuid) owner to postgres;
alter function public.dismiss_help_offer(uuid) owner to postgres;
alter function public.get_nearby_help_requests() owner to postgres;
alter function public.offer_help(uuid, text) owner to postgres;
alter function public.withdraw_help_offer(uuid) owner to postgres;
alter function public.get_my_help_offers() owner to postgres;

-- Supabase grants execute on new functions to anon and authenticated by default. Called directly,
-- help_request_visible_to would answer "can resident Y see request X", and the purge would let any
-- client trigger deletes, so no helper is executable by a client.
revoke execute on function public.check_resident_text(text, integer, integer, text, boolean) from public, anon, authenticated;
revoke execute on function public.help_request_ended_at(public.help_requests) from public, anon, authenticated;
revoke execute on function public.help_request_hidden_reason(public.help_requests) from public, anon, authenticated;
revoke execute on function public.help_request_visible_to(public.help_requests, uuid) from public, anon, authenticated;
revoke execute on function public.help_open_count(uuid) from public, anon, authenticated;
revoke execute on function public.help_offer_state(public.help_offers) from public, anon, authenticated;
revoke execute on function public.purge_help_requests() from public, anon, authenticated;

revoke execute on function public.create_help_request(text, text, text) from public, anon;
revoke execute on function public.update_help_request(uuid, text, text) from public, anon;
revoke execute on function public.renew_help_request(uuid) from public, anon;
revoke execute on function public.close_help_request(uuid) from public, anon;
revoke execute on function public.delete_help_request(uuid) from public, anon;
revoke execute on function public.get_my_help_requests() from public, anon;
revoke execute on function public.get_my_help_request_offers() from public, anon;
revoke execute on function public.accept_help_offer(uuid) from public, anon;
revoke execute on function public.dismiss_help_offer(uuid) from public, anon;
revoke execute on function public.get_nearby_help_requests() from public, anon;
revoke execute on function public.offer_help(uuid, text) from public, anon;
revoke execute on function public.withdraw_help_offer(uuid) from public, anon;
revoke execute on function public.get_my_help_offers() from public, anon;

grant execute on function public.create_help_request(text, text, text) to authenticated;
grant execute on function public.update_help_request(uuid, text, text) to authenticated;
grant execute on function public.renew_help_request(uuid) to authenticated;
grant execute on function public.close_help_request(uuid) to authenticated;
grant execute on function public.delete_help_request(uuid) to authenticated;
grant execute on function public.get_my_help_requests() to authenticated;
grant execute on function public.get_my_help_request_offers() to authenticated;
grant execute on function public.accept_help_offer(uuid) to authenticated;
grant execute on function public.dismiss_help_offer(uuid) to authenticated;
grant execute on function public.get_nearby_help_requests() to authenticated;
grant execute on function public.offer_help(uuid, text) to authenticated;
grant execute on function public.withdraw_help_offer(uuid) to authenticated;
grant execute on function public.get_my_help_offers() to authenticated;
