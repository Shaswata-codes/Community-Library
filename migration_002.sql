
-- ============================================================================
-- COMMUNITY LIBRARY — DATABASE MIGRATION 002
-- Part 2: Reservations Feature
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. RESERVATIONS TABLE
-- ----------------------------------------------------------------------------

create table public.reservations (
  id           uuid primary key default gen_random_uuid(),

  member_id    uuid not null
               references public.members(id) on delete cascade,

  book_id      uuid not null
               references public.books(id) on delete cascade,

  reserved_at  timestamptz not null default now(),

  status       text not null default 'pending'
               check (status in ('pending', 'fulfilled', 'cancelled')),

  notified_at  timestamptz,

  fulfilled_at timestamptz
);


-- ----------------------------------------------------------------------------
-- 2. INDEXES
-- ----------------------------------------------------------------------------

create index idx_reservations_member
on public.reservations (member_id);

create index idx_reservations_book
on public.reservations (book_id);

-- A member can have only one open (pending) reservation
-- for the same book.

create unique index idx_unique_open_reservation
on public.reservations (member_id, book_id)
where status = 'pending';


-- ----------------------------------------------------------------------------
-- 3. ROW LEVEL SECURITY
-- ----------------------------------------------------------------------------

alter table public.reservations enable row level security;

-- Members can view only their own reservations.

create policy reservations_own_rows
on public.reservations
for select
using (auth.uid() = member_id);

-- Members can create reservations only for themselves.

create policy reservations_insert_own
on public.reservations
for insert
with check (auth.uid() = member_id);


-- ----------------------------------------------------------------------------
-- 4. VERIFICATION
-- ----------------------------------------------------------------------------

do $$
declare
  v_ok boolean;
begin

  -- Check 1: Reservations table exists.
  select exists (
    select 1
    from information_schema.tables
    where table_schema = 'public'
      and table_name = 'reservations'
  ) into v_ok;

  raise notice '[1/4] reservations table created .... %',
    case when v_ok then 'PASS' else 'FAIL' end;


  -- Check 2: Unique partial index exists.
  select exists (
    select 1
    from pg_indexes
    where schemaname = 'public'
      and indexname = 'idx_unique_open_reservation'
  ) into v_ok;

  raise notice '[2/4] duplicate prevention index ... %',
    case when v_ok then 'PASS' else 'FAIL' end;


  -- Check 3: RLS is enabled.
  select relrowsecurity
  from pg_class
  where oid = 'public.reservations'::regclass
  into v_ok;

  raise notice '[3/4] row level security enabled ... %',
    case when v_ok then 'PASS' else 'FAIL' end;


  -- Check 4: Both policies exist.
  select count(*) = 2
  from pg_policies
  where schemaname = 'public'
    and tablename = 'reservations'
  into v_ok;

  raise notice '[4/4] security policies created ... %',
    case when v_ok then 'PASS' else 'FAIL' end;

end $$;

-- END MIGRATION 002
