-- OPTIONAL, run AFTER 0001_demo_seed and after variants exist (owner enters sizes/prices in admin).
update public.products set inspired_by = v.i from (values
 ('dosa-hitam','LV Ombre Nomade'),('takhta','Creed Aventus'),('buruan','Azzaro The Most Wanted EDP'),('mekar-liar','Marc-Antoine Barrois Tilia'),
 ('angin-kota','Imperial Bois'),('berteduh','Beach Hut Man'),('surat-rindu','Mon Paris'),('gadis-riuh','VS Bombshell')) as v(s,i) where products.slug = v.s;

-- Owner decision: opening stock = 3 for every variant. Idempotent and safe: only raises rows that are still unstocked
-- (on_hand = 0, nothing reserved); never lowers or overwrites real stock. Logged as a stock movement.
with up as (
  insert into public.inventory(variant_id, on_hand) select id, 3 from public.variants
  on conflict (variant_id) do update set on_hand = 3 where public.inventory.on_hand = 0 and public.inventory.reserved = 0
  returning variant_id)
insert into public.inventory_movements(variant_id, delta, reason) select variant_id, 3, 'opening stock (owner: 3 per variant)' from up;
