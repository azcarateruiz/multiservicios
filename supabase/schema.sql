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

-- Contacto de la otra parte: solo si el cliente asignó el trabajo a la empresa y ella lo aceptó.
create or replace function public.puede_ver_contacto(otro text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
    from public.docs t
    cross join lateral jsonb_each(case when jsonb_typeof(t.data -> 'items') = 'object' then t.data -> 'items' else '{}'::jsonb end) j
    join public.docs p on p.col = 'postulaciones' and p.id = j.value ->> 'asignado'
    where t.col = 'trabajos'
      and j.value ->> 'estado' = 'asignado'
      and p.data -> 'items' -> (t.id || '~' || j.key) ->> 'aceptado' = 'true'
      and ((t.id = auth.uid()::text and p.id = otro)      -- soy el cliente, veo a la empresa
        or (t.id = otro and p.id = auth.uid()::text))     -- soy la empresa, veo al cliente
  );
$$;
revoke execute on function public.puede_ver_contacto(text) from public, anon;
grant execute on function public.puede_ver_contacto(text) to authenticated;
drop policy if exists docs_read_contacto on public.docs;
create policy docs_read_contacto on public.docs for select to authenticated using (
  col = 'contactos' and public.puede_ver_contacto(id)
);

-- Candado extra: trabajos y postulaciones son públicos, así que nunca guardan contactos,
-- aunque una versión vieja de la página los mande.
create or replace function public.quita_contactos() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.col in ('trabajos', 'postulaciones') and jsonb_typeof(new.data -> 'items') = 'object' then
    new.data := jsonb_set(new.data, '{items}', (
      select coalesce(jsonb_object_agg(key, case when jsonb_typeof(value) = 'object'
        then value - 'contactoCliente' - 'contacto' else value end), '{}'::jsonb)
      from jsonb_each(new.data -> 'items')));
  end if;
  return new;
end $$;
drop trigger if exists quita_contactos on public.docs;
create trigger quita_contactos before insert or update on public.docs
  for each row execute function public.quita_contactos();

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
