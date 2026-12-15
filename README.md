# Multiservicios: versión web (GitHub Pages + Supabase)

This is the Multiservicios MVP adapted to run outside claude.ai. It is published with GitHub Pages from the **azcarateruiz** GitHub account and stores its data in that account's Supabase.

The GitHub account JoseAndresAzcarateRuiz is only for Janus. Don't use it here.

## Files

| File | What it is |
|---|---|
| `index.html` | Generated in the multiservicios repo (`node web/build.js`) from `mvp/index.html`. |
| `supabase-adapter.js` | Provides the claude.ai runtime interface (`claude.use('db'\|'user'\|'assets')`) on top of Supabase, plus the Entrar / Salir button with sign-in by emailed link. |
| `config.js` | The Supabase project's URL and public key (anon / publishable). Never the service_role key. |
| `supabase/schema.sql` | Tables, access rules, Realtime and the bucket for portfolio photos. |

## Set up Supabase (once)

1. In Supabase (azcarateruiz account), create a project. Region: closest to Mexico.
2. Open **SQL Editor**, paste all of `supabase/schema.sql` and run it.
3. In the same editor, register yourself as admin:
   `insert into public.admins (email) values ('your-email') on conflict do nothing;`
4. Under **Authentication > URL Configuration**:
   - **Site URL:** `https://azcarateruiz.github.io/multiservicios/`
   - **Redirect URLs:** `https://azcarateruiz.github.io/multiservicios/**`
5. Under **Project Settings > API**, copy the **Project URL** and the **anon / publishable key** into `config.js`.

## Publish

From the root of this repo, after `node web/build.js`:

```
git subtree push --prefix web https://github.com/azcarateruiz/multiservicios.git main
```

In the azcarateruiz repo, go to **Settings > Pages** and set it to deploy from branch `main`, folder `/ (root)`.

## Notes

- Each page document (profiles, contacts, jobs, proposals, verifications, catalog) is one row in `public.docs`, with its JSON in `data`.
- Supabase's free email delivery sends few messages per hour. That's enough for testing. Before opening it to the public, set up your own SMTP under Authentication > Emails.
- Data saved in the claude.ai artifact is not copied here. The Supabase version starts empty, with only Ecop and Control integral de obra preloaded.
