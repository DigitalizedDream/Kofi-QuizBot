insert into public.game_command_catalog (command_key, description, usage, enabled, behavior)
values ('cmds', 'Lists the commands available to the administrator who ran it.', '.cmds', true, '{}'::jsonb)
on conflict (command_key) do update
set description = excluded.description,
    usage = excluded.usage,
    enabled = true;

update public.game_admin_roles
set allowed_commands = array(
  select distinct command_key
  from unnest(coalesce(allowed_commands, '{}'::text[]) || array['cmds']::text[]) as command_key
  order by command_key
),
updated_at = now()
where not ('cmds' = any(coalesce(allowed_commands, '{}'::text[])));
