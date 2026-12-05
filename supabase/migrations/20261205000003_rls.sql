-- ہم-Dard — Row Level Security.
-- Reads: each role sees only its own rows (admins see everything).
-- Writes: NONE from clients. All mutations go through SECURITY DEFINER RPCs.

do $$
declare t text;
begin
  foreach t in array array[
    'profiles','cities','areas','doctor_profiles','doctor_areas','wallets','wallet_transactions',
    'topup_requests','patient_posts','appointments','doctor_patient_links','appointment_status_history',
    'patient_alerts','ops_flags','disputes'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke insert, update, delete, truncate on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- Reference data
create policy "cities readable"  on public.cities for select to anon, authenticated using (true);
create policy "areas readable"   on public.areas  for select to anon, authenticated using (true);

-- Identity
create policy "own profile"      on public.profiles for select to authenticated
  using (id = auth.uid() or public.is_admin());

-- Doctors (CNIC/documents: owner + admin only)
create policy "own doctor profile" on public.doctor_profiles for select to authenticated
  using (user_id = auth.uid() or public.is_admin());
create policy "own doctor areas"   on public.doctor_areas for select to authenticated
  using (doctor_id = auth.uid() or public.is_admin());

-- Wallet
create policy "own wallet" on public.wallets for select to authenticated
  using (doctor_id = auth.uid() or public.is_admin());
create policy "own ledger" on public.wallet_transactions for select to authenticated
  using (public.is_admin() or exists (select 1 from public.wallets w where w.id = wallet_id and w.doctor_id = auth.uid()));
create policy "own topups" on public.topup_requests for select to authenticated
  using (doctor_id = auth.uid() or public.is_admin());

-- Leads: patient sees own posts; the accepting doctor sees full details only after acceptance.
-- (Open leads reach doctors only through get_lead_feed(), which masks contact data.)
create policy "post visibility" on public.patient_posts for select to authenticated
  using (patient_id = auth.uid() or accepted_by = auth.uid() or public.is_admin());

create policy "appointment participants" on public.appointments for select to authenticated
  using (patient_id = auth.uid() or doctor_id = auth.uid() or public.is_admin());

create policy "link participants" on public.doctor_patient_links for select to authenticated
  using (patient_id = auth.uid() or doctor_id = auth.uid() or public.is_admin());

create policy "history participants" on public.appointment_status_history for select to authenticated
  using (public.is_admin() or exists (select 1 from public.appointments a where a.id = appointment_id
                                       and (a.patient_id = auth.uid() or a.doctor_id = auth.uid())));

create policy "own alerts" on public.patient_alerts for select to authenticated
  using (patient_id = auth.uid() or public.is_admin());

create policy "admin flags" on public.ops_flags for select to authenticated
  using (public.is_admin());

create policy "dispute participants" on public.disputes for select to authenticated
  using (public.is_admin() or exists (select 1 from public.appointments a where a.id = appointment_id
                                       and (a.patient_id = auth.uid() or a.doctor_id = auth.uid())));
