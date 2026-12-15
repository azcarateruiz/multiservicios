-- Multiservicios · esquema de Supabase
-- Correr una vez en el proyecto de Supabase de azcarateruiz: SQL Editor > New query > pegar todo > Run.
-- Guarda cada "documento" de la app (perfiles, contactos, trabajos, etc.) como JSON en una sola tabla,
-- con las mismas reglas de acceso que tenía la versión de claude.ai.

create table if not exists public.docs (
  col        text not null,
  id         text not null,
  data       jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (col, id)
);

-- Administradores: quienes ven la pestaña Verificación, todos los contactos y las notas internas.
create table if not exists public.admins (
  email text primary key
);
alter table public.admins enable row level security;  -- nadie la lee desde la app; se llena aquí en SQL

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.admins a where lower(a.email) = lower(auth.jwt() ->> 'email'));
$$;
grant execute on function public.is_admin() to anon, authenticated;

alter table public.docs enable row level security;

drop policy if exists docs_read   on public.docs;
drop policy if exists docs_insert on public.docs;
drop policy if exists docs_update on public.docs;
drop policy if exists docs_delete on public.docs;

-- Leer: lo público lo ve cualquiera; tus contactos los ves tú; el administrador ve todo.
create policy docs_read on public.docs for select using (
  col in ('perfiles', 'verificaciones', 'catalogo', 'trabajos', 'postulaciones')
  or (col = 'contactos' and id = auth.uid()::text)
  or public.is_admin()
);

-- Escribir: cada quien su propio documento; categorías cualquiera con sesión; el administrador todo.
create policy docs_insert on public.docs for insert with check (
  (col in ('perfiles', 'contactos', 'trabajos', 'postulaciones') and id = auth.uid()::text)
  or (col = 'catalogo' and auth.uid() is not null)
  or public.is_admin()
);
create policy docs_update on public.docs for update using (
  (col in ('perfiles', 'contactos', 'trabajos', 'postulaciones') and id = auth.uid()::text)
  or (col = 'catalogo' and auth.uid() is not null)
  or public.is_admin()
) with check (
  (col in ('perfiles', 'contactos', 'trabajos', 'postulaciones') and id = auth.uid()::text)
  or (col = 'catalogo' and auth.uid() is not null)
  or public.is_admin()
);
create policy docs_delete on public.docs for delete using (
  (col in ('perfiles', 'contactos', 'trabajos', 'postulaciones') and id = auth.uid()::text)
  or public.is_admin()
);

-- Avisos en vivo (Realtime) para que las listas se actualicen solas.
do $$ begin
  alter publication supabase_realtime add table public.docs;
exception when duplicate_object then null; end $$;

-- Fotos del portafolio: se ven públicamente; cada empresa sube sólo a su carpeta.
insert into storage.buckets (id, name, public) values ('portafolio', 'portafolio', true)
  on conflict (id) do nothing;
drop policy if exists portafolio_read   on storage.objects;
drop policy if exists portafolio_insert on storage.objects;
drop policy if exists portafolio_delete on storage.objects;
create policy portafolio_read on storage.objects for select using (bucket_id = 'portafolio');
create policy portafolio_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'portafolio' and (storage.foldername(name))[1] = auth.uid()::text);
create policy portafolio_delete on storage.objects for delete to authenticated
  using (bucket_id = 'portafolio' and (storage.foldername(name))[1] = auth.uid()::text);

-- Tu correo de administrador (cámbialo y corre esta línea):
-- insert into public.admins (email) values ('TU_CORREO_DE_ADMIN') on conflict do nothing;
