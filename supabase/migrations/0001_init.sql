-- tasks 表
create table if not exists public.tasks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  parent_id uuid references public.tasks(id),  -- 不带 on delete cascade,软删除靠应用层级联
  title text not null,
  notes text,
  status text not null default 'todo'
    check (status in ('todo','doing','done','cancelled')),
  due_at timestamptz,
  sort_order int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),  -- 客户端写入,服务端不覆盖
  deleted_at timestamptz  -- 软删除墓碑,非空=已删除
);

create index if not exists tasks_user_idx on public.tasks(user_id);
create index if not exists tasks_parent_idx on public.tasks(parent_id);
create index if not exists tasks_updated_idx on public.tasks(updated_at);

-- task_comments 表(纯追加)
create table if not exists public.task_comments (
  id uuid primary key default gen_random_uuid(),
  task_id uuid not null references public.tasks(id),  -- 软删除,不用 db cascade
  user_id uuid not null references auth.users(id) on delete cascade,
  content text not null,
  created_at timestamptz not null default now()
);

create index if not exists comments_task_idx on public.task_comments(task_id);
create index if not exists comments_user_idx on public.task_comments(user_id);

-- 开启 RLS
alter table public.tasks enable row level security;
alter table public.task_comments enable row level security;

-- tasks: 4 条策略,均限制 auth.uid() = user_id
create policy "tasks_select_own" on public.tasks
  for select using (auth.uid() = user_id);
create policy "tasks_insert_own" on public.tasks
  for insert with check (auth.uid() = user_id);
create policy "tasks_update_own" on public.tasks
  for update using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "tasks_delete_own" on public.tasks
  for delete using (auth.uid() = user_id);

-- task_comments: 仅 select + insert(评论只追加,不改不删)
create policy "comments_select_own" on public.task_comments
  for select using (auth.uid() = user_id);
create policy "comments_insert_own" on public.task_comments
  for insert with check (auth.uid() = user_id);
