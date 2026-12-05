-- OPTIONAL, STAGING ONLY. Do NOT run against production: demo values are not owner-approved data.
-- Products come from data/catalogue_seed.json (names only); everything is unpublished until the owner publishes.
insert into public.products (slug, name, active) values
 ('dosa-hitam','DOSA HITAM',false),('takhta','TAKHTA',false),('buruan','BURUAN',false),('mekar-liar','MEKAR LIAR',false),
 ('angin-kota','ANGIN KOTA',false),('berteduh','BERTEDUH',false),('surat-rindu','SURAT RINDU',false),('gadis-riuh','GADIS RIUH',false)
on conflict (slug) do nothing;
-- No prices, stock, shipping rates, contacts or reward rules are seeded. The owner enters them in the admin panel.
