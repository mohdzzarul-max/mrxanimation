-- Owner-supplied reference shown on the product page (app flag showInspiredBy). Nullable; public read like other product columns.
alter table public.products add column if not exists inspired_by text check (inspired_by is null or char_length(inspired_by) <= 120);
