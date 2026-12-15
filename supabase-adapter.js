/* Multiservicios · adaptador Supabase
   La app se escribió para el runtime de claude.ai (claude.use('db'|'user'|'assets')).
   Este archivo ofrece esa misma interfaz sobre Supabase, para que index.html no cambie:
   - db.collection(col).onSnapshot(fn, err)  -> tabla public.docs filtrada por col, con Realtime
   - db.doc('col/id').set|update|delete|onSnapshot
   - user.id() -> id de la sesión; user.canEdit() -> es administrador (public.is_admin())
   - assets.upload(blob) -> Storage, bucket "portafolio"
   Además pone en la cabecera el botón Entrar / Salir (entrada con liga por correo). */
(function () {
  const C = window.MS_CONFIG || {};
  const sb = C.url && C.anonKey && window.supabase
    ? window.supabase.createClient(C.url, C.anonKey, { auth: { flowType: 'pkce', detectSessionInUrl: true, persistSession: true } })
    : null;
  window.msSupabase = sb;

  const isObj = v => v && typeof v === 'object' && !Array.isArray(v);
  const merge = (a, b) => { if (!isObj(b)) return b; const o = isObj(a) ? { ...a } : {}; for (const k in b) o[k] = merge(o[k], b[k]); return o; };
  const split = p => { const i = p.indexOf('/'); return [p.slice(0, i), p.slice(i + 1)]; };
  const session = async () => (sb ? (await sb.auth.getSession()).data.session : null);

  let chn = 0;
  function listen(col, run) {
    let t; const kick = () => { clearTimeout(t); t = setTimeout(run, 120); };
    const ch = sb.channel('ms-' + col + '-' + (++chn))
      .on('postgres_changes', { event: '*', schema: 'public', table: 'docs', filter: 'col=eq.' + col }, kick)
      .subscribe();
    return () => sb.removeChannel(ch);
  }
  async function getRow(col, id) {
    const { data, error } = await sb.from('docs').select('data').eq('col', col).eq('id', id).maybeSingle();
    if (error) throw error;
    return data ? data.data : null;
  }
  async function put(col, id, data) {
    const { error } = await sb.from('docs').upsert({ col, id, data, updated_at: new Date().toISOString() });
    if (error) throw error;
  }

  const db = {
    collection(col) {
      return {
        onSnapshot(fn, err) {
          const run = async () => {
            const { data, error } = await sb.from('docs').select('id,data').eq('col', col);
            if (error) { err && err(error); return; }
            fn({ docs: data.map(r => ({ id: r.id, data: () => r.data })) });
          };
          run();
          return listen(col, run);
        }
      };
    },
    doc(path) {
      const [col, id] = split(path);
      return {
        set: data => put(col, id, data),
        async update(part) {
          const cur = await getRow(col, id);
          if (cur === null) throw new Error('No existe ' + path);
          await put(col, id, merge(cur, part));
        },
        async delete() {
          const { error } = await sb.from('docs').delete().eq('col', col).eq('id', id);
          if (error) throw error;
        },
        onSnapshot(fn, err) {
          const run = async () => {
            try { const d = await getRow(col, id); fn({ exists: d !== null, data: () => d }); }
            catch (e) { err && err(e); }
          };
          run();
          return listen(col, run);
        }
      };
    }
  };

  const user = {
    async id() { const s = await session(); return s ? s.user.id : null; },
    async canEdit() {
      if (!(await session())) return false;
      const { data, error } = await sb.rpc('is_admin');
      return !error && data === true;
    },
    async email() { const s = await session(); return s ? s.user.email : null; }
  };

  const assets = {
    async upload(blob) {
      const s = await session();
      if (!s) throw new Error('Sin sesión');
      const ext = (blob.type && blob.type.split('/')[1]) || 'jpg';
      const path = s.user.id + '/' + Date.now().toString(36) + Math.random().toString(36).slice(2, 7) + '.' + ext;
      const { error } = await sb.storage.from('portafolio').upload(path, blob, { contentType: blob.type || 'image/jpeg' });
      if (error) throw error;
      return { id: path, url: sb.storage.from('portafolio').getPublicUrl(path).data.publicUrl };
    }
  };

  window.claude = {
    async use(name) {
      if (!sb) throw new Error('Supabase no está configurado (config.js)');
      await sb.auth.getSession(); // termina de leer la liga de acceso, si la hay
      if (location.search.includes('code=')) history.replaceState(null, '', location.pathname + location.hash);
      return { db, user, assets }[name];
    }
  };

  /* ---------- Entrar / Salir ---------- */
  const css = `.auth{display:flex;align-items:center;gap:8px;margin-left:auto}
.auth .mail{font-size:13px;color:var(--ink-3);max-width:16em;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
dialog.login{border:0;border-radius:14px;padding:24px;max-width:380px;width:calc(100% - 32px);box-shadow:0 8px 24px rgba(34,35,37,.14)}
dialog.login::backdrop{background:rgba(1,38,24,.45)}
dialog.login h2{font-size:22px;margin:0 0 6px}dialog.login p{margin:0 0 16px;color:var(--ink-2);font-size:15px}
dialog.login .row2{display:flex;gap:8px;justify-content:flex-end;margin-top:16px}`;
  function mount() {
    const row = document.querySelector('header.top .row');
    if (!row) return;
    const st = document.createElement('style'); st.textContent = css; document.head.appendChild(st);
    const box = document.createElement('div'); box.className = 'auth'; row.insertBefore(box, row.querySelector('nav'));
    const dlg = document.createElement('dialog'); dlg.className = 'login';
    dlg.innerHTML = `<form method="dialog" id="loginForm"><h2>Entrar</h2><p>Escribe tu correo y te mandamos una liga para entrar. No necesitas contraseña.</p>
<label class="f">Correo<input type="email" id="loginMail" required autocomplete="email"></label>
<p class="note" id="loginMsg" style="margin:12px 0 0"></p>
<div class="row2"><button class="b" type="button" id="loginCancel">Cancelar</button><button class="b pri" type="submit" id="loginGo">Mandar liga</button></div></form>`;
    document.body.appendChild(dlg);
    dlg.querySelector('#loginCancel').onclick = () => dlg.close();
    dlg.querySelector('#loginForm').onsubmit = async e => {
      e.preventDefault();
      const mail = dlg.querySelector('#loginMail').value.trim(), msg = dlg.querySelector('#loginMsg'), go = dlg.querySelector('#loginGo');
      go.disabled = true; msg.textContent = 'Enviando…';
      const { error } = await sb.auth.signInWithOtp({ email: mail, options: { emailRedirectTo: location.origin + location.pathname } });
      go.disabled = false;
      msg.textContent = error ? 'No se pudo enviar la liga. Revisa el correo e intenta de nuevo.' : 'Listo. Abre la liga que te llegó a ' + mail + ' desde este mismo navegador.';
    };
    const paint = async () => {
      if (!sb) { box.innerHTML = ''; return; }
      const s = await session();
      if (s) {
        box.innerHTML = `<span class="mail"></span><button class="b sm" type="button" id="logout">Salir</button>`;
        box.querySelector('.mail').textContent = s.user.email || '';
        box.querySelector('#logout').onclick = async () => { await sb.auth.signOut(); location.hash = ''; location.reload(); };
      } else {
        box.innerHTML = `<button class="b pri sm" type="button" id="login">Entrar</button>`;
        box.querySelector('#login').onclick = () => { dlg.querySelector('#loginMsg').textContent = ''; dlg.showModal(); };
      }
    };
    paint();
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', mount); else mount();
})();
