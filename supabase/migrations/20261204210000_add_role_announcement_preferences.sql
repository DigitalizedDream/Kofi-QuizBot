alter table public.game_admin_roles
  add column if not exists announce_join boolean not null default true,
  add column if not exists announce_leave boolean not null default true;
