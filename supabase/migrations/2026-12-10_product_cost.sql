-- Harga dasar (modal) per produk, untuk menghitung keuntungan di panel admin.
-- Sengaja di tabel TERPISAH: tabel products bisa dibaca publik, jadi modal tidak boleh ditaruh di sana.
-- Tabel ini hanya bisa dibaca/ditulis admin. Aman diulang.

create table if not exists public.product_costs (
  product_id  uuid primary key references public.products(id) on delete cascade,
  cost_price  integer not null check (cost_price >= 0),   -- rupiah, harga dasar / modal
  updated_at  timestamptz not null default now()
);

alter table public.product_costs enable row level security;
revoke all on public.product_costs from anon;

drop policy if exists product_costs_admin_select on public.product_costs;
drop policy if exists product_costs_admin_insert on public.product_costs;
drop policy if exists product_costs_admin_update on public.product_costs;
drop policy if exists product_costs_admin_delete on public.product_costs;
create policy product_costs_admin_select on public.product_costs
  for select to authenticated using ((select public.is_admin()));
create policy product_costs_admin_insert on public.product_costs
  for insert to authenticated with check ((select public.is_admin()));
create policy product_costs_admin_update on public.product_costs
  for update to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy product_costs_admin_delete on public.product_costs
  for delete to authenticated using ((select public.is_admin()));

create or replace trigger product_costs_updated_at before update on public.product_costs
  for each row execute function public.set_updated_at();

-- Izin tabel untuk panel admin (RLS di atas tetap membatasi ke akun admin saja)
grant select, insert, update, delete on public.product_costs to authenticated;
