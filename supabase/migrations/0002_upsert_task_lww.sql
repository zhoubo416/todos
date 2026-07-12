-- LWW 安全的任务 upsert:仅当传入 updated_at 严格晚于现有行时才覆盖。
-- security invoker 使其在调用者 RLS 下执行(只能写自己的行)。
create or replace function public.upsert_task_lww(
  p_id uuid,
  p_user_id uuid,
  p_parent_id uuid,
  p_title text,
  p_notes text,
  p_status text,
  p_due_at timestamptz,
  p_sort_order int,
  p_created_at timestamptz,
  p_updated_at timestamptz,
  p_deleted_at timestamptz
) returns void
language sql
security invoker
as $$
  insert into public.tasks as t (
    id, user_id, parent_id, title, notes, status,
    due_at, sort_order, created_at, updated_at, deleted_at
  ) values (
    p_id, p_user_id, p_parent_id, p_title, p_notes, p_status,
    p_due_at, p_sort_order, p_created_at, p_updated_at, p_deleted_at
  )
  on conflict (id) do update set
    parent_id = excluded.parent_id,
    title = excluded.title,
    notes = excluded.notes,
    status = excluded.status,
    due_at = excluded.due_at,
    sort_order = excluded.sort_order,
    updated_at = excluded.updated_at,
    deleted_at = excluded.deleted_at
  where excluded.updated_at > t.updated_at;
$$;
