-- Local only: runs AFTER migrations + seed.

-- Realtime emulation: the gateway LISTENs on this channel and pushes rows to subscribed apps.
create or replace function internal.notify_change() returns trigger language plpgsql as $$
begin
  perform pg_notify('humdard_changes', json_build_object(
    'table', TG_TABLE_NAME, 'type', TG_OP, 'record', row_to_json(NEW))::text);
  return NEW;
end $$;

create trigger rt_appointments after insert or update on public.appointments
  for each row execute function internal.notify_change();
create trigger rt_patient_alerts after insert or update on public.patient_alerts
  for each row execute function internal.notify_change();

-- Ops admin account for local testing: admin@humdard.local / admin123
insert into auth.users (email, encrypted_password, raw_user_meta_data)
values ('admin@humdard.local', crypt('admin123', gen_salt('bf')), '{"full_name":"Ops Admin"}');
update public.profiles set role = 'ADMIN' where email = 'admin@humdard.local';

notify pgrst, 'reload schema';
