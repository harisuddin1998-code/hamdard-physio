-- ہم-Dard — Supabase platform wiring: private storage buckets, realtime, scheduled jobs.

-- ───────────── Storage (private buckets; files live under "<auth.uid()>/...") ─────────────
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('doctor-docs',  'doctor-docs',  false, 5242880, array['image/jpeg','image/png','image/webp','application/pdf']),
  ('topup-proofs', 'topup-proofs', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

create policy "upload own docs" on storage.objects for insert to authenticated
  with check (bucket_id in ('doctor-docs','topup-proofs')
              and (storage.foldername(name))[1] = auth.uid()::text);

create policy "read own docs or admin" on storage.objects for select to authenticated
  using (bucket_id in ('doctor-docs','topup-proofs')
         and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));

-- ───────────── Realtime: live alert prompts & status tracker ─────────────
alter publication supabase_realtime add table public.patient_alerts, public.appointments;

-- ───────────── Scheduler ─────────────
create extension if not exists pg_cron;
select cron.schedule('humdard-jobs', '*/5 * * * *', $$select internal.run_scheduled_jobs()$$);
