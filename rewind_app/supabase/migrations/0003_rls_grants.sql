-- Default deny. RLS on every exposed table; explicit least-privilege grants.

revoke all on all tables in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;
revoke execute on all functions in schema public from public, anon, authenticated;
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke execute on functions from public, anon, authenticated;

do $$ declare t record; begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t.tablename);
  end loop;
end $$;

-- ---------- public catalogue (anonymous read of published data only) ----------
grant select on public.products, public.product_images, public.variants, public.banners to anon, authenticated;
grant select on public.variant_availability, public.product_sales to anon, authenticated;
grant execute on function public.public_config() to anon, authenticated;
grant execute on function public.quote_order(jsonb) to anon, authenticated;

create policy products_public_read on public.products for select to anon, authenticated using (active);
create policy product_images_public_read on public.product_images for select to anon, authenticated
  using (exists (select 1 from public.products p where p.id = product_id and p.active));
create policy variants_public_read on public.variants for select to anon, authenticated
  using (active and exists (select 1 from public.products p where p.id = product_id and p.active));
create policy banners_public_read on public.banners for select to anon, authenticated
  using (active and (starts_at is null or starts_at <= now()) and (ends_at is null or ends_at > now()));

-- ---------- customer: own records ----------
grant select on public.profiles to authenticated;
grant update (display_name, phone, locale, marketing_opt_in, order_notifications) on public.profiles to authenticated;
create policy profiles_self_read on public.profiles for select to authenticated using (user_id = auth.uid());
create policy profiles_self_update on public.profiles for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

grant select, insert, update, delete on public.addresses to authenticated;
create policy addresses_own on public.addresses for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

grant select on public.orders, public.order_items, public.shipments to authenticated;   -- writes: server logic only
create policy orders_own_read on public.orders for select to authenticated using (user_id = auth.uid());
create policy order_items_own_read on public.order_items for select to authenticated
  using (exists (select 1 from public.orders o where o.id = order_id and o.user_id = auth.uid()));
create policy shipments_own_read on public.shipments for select to authenticated
  using (exists (select 1 from public.orders o where o.id = order_id and o.user_id = auth.uid()));

grant select on public.members, public.points_ledger to authenticated;
create policy members_own_read on public.members for select to authenticated using (user_id = auth.uid());
create policy ledger_own_read on public.points_ledger for select to authenticated using (member_user_id = auth.uid());
grant execute on function public.ensure_member() to authenticated;
grant select on public.rewards to authenticated;
create policy rewards_read on public.rewards for select to authenticated using (active);

grant select, update (read_at) on public.notification_inbox to authenticated;
create policy inbox_own_read on public.notification_inbox for select to authenticated using (user_id = auth.uid());
create policy inbox_own_mark on public.notification_inbox for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

grant select, insert, update (revoked_at), delete on public.device_tokens to authenticated;
create policy tokens_own on public.device_tokens for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

grant execute on function public.request_account_deletion() to authenticated;
grant select, insert on public.deletion_requests to authenticated;
create policy deletion_own_read on public.deletion_requests for select to authenticated using (user_id = auth.uid());

-- ---------- admin (server-side role in admin_roles; never JWT/user metadata) ----------
grant execute on function public.is_admin() to authenticated;
grant select on public.admin_roles to authenticated;
create policy admin_roles_self on public.admin_roles for select to authenticated using (user_id = auth.uid() or public.is_admin());

do $$ declare t text; begin
  -- admin read on operational tables
  foreach t in array array['orders','order_items','shipments','members','points_ledger','inventory','inventory_movements','stock_reservations','payment_attempts','payment_events','voucher_redemptions','audit_log','deletion_requests','notification_outbox','profiles','addresses'] loop
    execute format('grant select on public.%I to authenticated', t);
    execute format('create policy %I on public.%I for select to authenticated using (public.is_admin())', t || '_admin_read', t);
  end loop;
  -- admin full write on configuration tables
  foreach t in array array['products','product_images','variants','banners','shipping_rules','vouchers','app_settings','reward_rules','rewards'] loop
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('create policy %I on public.%I for all to authenticated using (public.is_admin()) with check (public.is_admin())', t || '_admin_all', t);
  end loop;
end $$;
-- admin sees unpublished products/variants too (read policy above is OR-ed with public read).
grant select on public.inventory to authenticated;

grant execute on function
  public.admin_adjust_stock(uuid, int, text), public.admin_set_fulfillment(uuid, public.fulfillment_status, text, text),
  public.admin_mark_refunded(uuid, boolean, text), public.admin_adjust_points(uuid, int, text),
  public.admin_dashboard(date, date), public.admin_export_orders_csv(date, date), public.admin_process_deletion(uuid)
  to authenticated;   -- each re-checks is_admin() internally

-- ---------- service role only (edge functions) ----------
revoke all on function public.create_order(uuid, jsonb, text, int), public.register_payment_attempt(uuid, text),
  public.set_attempt_bill(uuid, text, text), public.get_attempt(uuid), public.mark_attempt_ambiguous(uuid), public.apply_payment_event(text, text, boolean, int),
  public.expire_order(uuid), public.list_expirable_orders(), public.check_rate_limit(text, int, int), public._compute_quote(jsonb, text, text, uuid),
  public._release_order(uuid), public._audit(text, text, jsonb), public._require_admin(), public.handle_new_user(), public.ensure_inventory_row(), public._audit_trigger()
  from public, anon, authenticated;
grant execute on function public.create_order(uuid, jsonb, text, int), public.register_payment_attempt(uuid, text),
  public.set_attempt_bill(uuid, text, text), public.get_attempt(uuid), public.mark_attempt_ambiguous(uuid), public.apply_payment_event(text, text, boolean, int),
  public.expire_order(uuid), public.list_expirable_orders(), public.check_rate_limit(text, int, int) to service_role;
grant all on all tables in schema public to service_role;
grant all on all sequences in schema public to service_role;
-- note: _compute_quote/_audit/_require_admin are invoked by SECURITY DEFINER functions owned by the same role.

-- ---------- storage: public product images, admin-only uploads, size/type limits ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('product-images', 'product-images', true, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = true, file_size_limit = 5242880, allowed_mime_types = array['image/jpeg','image/png','image/webp'];

create policy product_images_read on storage.objects for select using (bucket_id = 'product-images');
create policy product_images_admin_write on storage.objects for insert to authenticated with check (bucket_id = 'product-images' and public.is_admin());
create policy product_images_admin_update on storage.objects for update to authenticated using (bucket_id = 'product-images' and public.is_admin());
create policy product_images_admin_delete on storage.objects for delete to authenticated using (bucket_id = 'product-images' and public.is_admin());
