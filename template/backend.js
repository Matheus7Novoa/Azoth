/* =====================================================================
   AZOTH · ligação com o Supabase (contas, progresso, fórum, ranking, certificados)
   Se window.AZ_SUPABASE não tiver url e anonKey, nada aqui é usado e o app
   segue funcionando só com o aparelho (como antes).
   ===================================================================== */
window.azBackend = (function () {
  var cfg = window.AZ_SUPABASE || {};
  var configurado = !!(cfg.url && cfg.anonKey && !/COLE_AQUI|SEU-PROJETO/.test(cfg.url + cfg.anonKey));
  var SDK = "https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.120.0";
  var saveLido = null, clienteP = null, cli = null, sessao = null, perfil = null, ouvintes = [];

  function carregarSdk() {
    if (window.supabase && window.supabase.createClient) return Promise.resolve(window.supabase);
    return new Promise(function (res, rej) {
      var s = document.createElement("script"); s.src = SDK; s.async = true;
      s.onload = function () { res(window.supabase); }; s.onerror = function () { rej(new Error("Não foi possível carregar o Supabase.")); };
      document.head.appendChild(s);
    });
  }
  function cliente() {
    if (!configurado) return Promise.resolve(null);
    if (!clienteP) clienteP = carregarSdk().then(function (sb) {
      var c = sb.createClient(cfg.url, cfg.anonKey, { auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true, storageKey: "azoth-auth" } });
      cli = c;
      c.auth.onAuthStateChange(function (ev, s) {
        var antes = sessao && sessao.user && sessao.user.id;
        sessao = s || null;
        if (ev === "PASSWORD_RECOVERY") avisar({ tipo: "recuperar" });
        if ((sessao && sessao.user && sessao.user.id) !== antes) { perfil = null; carregarPerfil().then(function () { avisar({ tipo: sessao ? "entrou" : "saiu" }); acertarFuso(); }); }
      });
      return c.auth.getSession().then(function (r) { sessao = (r.data && r.data.session) || null; return carregarPerfil().then(function () { acertarFuso(); return c; }); });
    }).catch(function (e) { console.warn("[azBackend]", e); clienteP = null; return null; });
    return clienteP;
  }
  function avisar(ev) { ouvintes.slice().forEach(function (f) { try { f(estado(), ev); } catch (e) {} }); }
  function estado() {
    if (!configurado) return { configurado: false, logado: false };
    var u = sessao && sessao.user;
    return { configurado: true, logado: !!u, id: u ? u.id : null, email: u ? u.email : null, perfil: perfil };
  }
  async function carregarPerfil() {
    if (!sessao) { perfil = null; return null; }
    if (!cli) return null;   // (não espera clienteP: esta função roda dentro da criação dele)
    try { var r = await cli.rpc("az_meu_perfil"); perfil = (r.data && r.data[0]) || null; } catch (e) { perfil = null; }
    return perfil;
  }
  function acertarFuso() {
    try {
      var f = Intl.DateTimeFormat().resolvedOptions().timeZone;
      if (sessao && perfil && f && perfil.fuso !== f) cli.from("profiles").update({ fuso: f }).eq("id", sessao.user.id).then(function () { if (perfil) perfil.fuso = f; });
    } catch (e) { /* segue */ }
  }
  function erroPt(e) {
    var m = (e && (e.message || e.error_description)) || String(e || "Erro desconhecido.");
    var mapa = [
      [/Invalid login credentials/i, "E-mail ou senha incorretos."],
      [/Email not confirmed/i, "Confirme seu e-mail: enviamos um link para a sua caixa de entrada."],
      [/User already registered/i, "Este e-mail já tem conta. Use “Entrar”."],
      [/Password should be at least/i, "A senha precisa ter pelo menos 6 caracteres."],
      [/rate limit|too many/i, "Muitas tentativas. Espere um pouco e tente de novo."],
      [/duplicate key.*username/i, "Esse nome de usuário já está em uso."],
      [/Unable to validate email|invalid.*email/i, "E-mail inválido."],
      [/Failed to fetch|NetworkError|network/i, "Sem conexão com o servidor. Confira sua internet."],
      [/row-level security/i, "Você não tem permissão para isso (ou sua conta está suspensa)."],
      [/AZ_CADASTRO_PAUSADO|Database error saving new user/i, "Novos cadastros estão pausados no momento. Tente novamente mais tarde."],
      [/AZ_ASSINATURA_ATIVA/i, "Você tem uma assinatura ativa pela loja. Cancele a assinatura na loja antes de excluir a conta."],
    ];
    for (var i = 0; i < mapa.length; i++) if (mapa[i][0].test(m)) return mapa[i][1];
    return m;
  }
  async function exec(fn) {
    var c = await cliente(); if (!c) throw new Error("O servidor não está configurado.");
    var r = await fn(c);
    if (r && r.error) throw new Error(erroPt(r.error));
    return r ? r.data : null;
  }
  function precisaConta() { if (!sessao) throw new Error("Entre na sua conta para fazer isso."); return sessao.user.id; }
  function voltaPara() { return location.origin + location.pathname; }
  function limparSave(d) { var x = JSON.parse(JSON.stringify(d || {})); if (x.perfil) { delete x.perfil.senha; delete x.perfil.email; } return x; }

  if (configurado) cliente();   // já restaura a sessão ao abrir

  return {
    configurado: configurado,
    pronto: function () { return cliente().then(function () { return estado(); }); },
    estado: estado,
    aoMudar: function (f) { ouvintes.push(f); return function () { ouvintes = ouvintes.filter(function (g) { return g !== f; }); }; },
    erroPt: erroPt,

    /* ---------- conta ---------- */
    cadastrar: function (email, senha, username) {
      return exec(function (c) { return c.auth.signUp({ email: email, password: senha, options: { data: { username: username || "" }, emailRedirectTo: voltaPara() } }); })
        .then(function (d) { return { precisaConfirmar: !(d && d.session) }; });
    },
    entrar: function (email, senha) { return exec(function (c) { return c.auth.signInWithPassword({ email: email, password: senha }); }); },
    entrarComLink: function (email) { return exec(function (c) { return c.auth.signInWithOtp({ email: email, options: { emailRedirectTo: voltaPara() } }); }); },
    entrarComGoogle: function () { return exec(function (c) { return c.auth.signInWithOAuth({ provider: "google", options: { redirectTo: voltaPara() } }); }); },
    recuperarSenha: function (email) { return exec(function (c) { return c.auth.resetPasswordForEmail(email, { redirectTo: voltaPara() }); }); },
    trocarSenha: function (nova) { precisaConta(); return exec(function (c) { return c.auth.updateUser({ password: nova }); }); },
    sair: function () { return exec(function (c) { return c.auth.signOut(); }); },

    /* ---------- exclusão de conta ---------- */
    metodosLogin: function () {   // como a pessoa entra: "email", "google", "apple"…
      var u = sessao && sessao.user; if (!u) return [];
      var l = (u.identities || []).map(function (i) { return i.provider; });
      if (!l.length && u.app_metadata && u.app_metadata.providers) l = u.app_metadata.providers.slice();
      return l;
    },
    ultimoLogin: function () { return (sessao && sessao.user && sessao.user.last_sign_in_at) || null; },
    confirmarSenha: function (senha) {   // confere a senha sem trocar de conta
      var u = sessao && sessao.user; if (!u || !u.email) return Promise.reject(new Error("Entre na sua conta."));
      return exec(function (c) { return c.auth.signInWithPassword({ email: u.email, password: senha }); }).then(function () { return true; });
    },
    reentrarParaExcluir: function () {   // quem só usa o Google confirma entrando de novo (o Google pede a senha ou a biometria dele)
      return exec(function (c) { return c.auth.signInWithOAuth({ provider: "google", options: { redirectTo: voltaPara() + "?excluir=1", queryParams: { prompt: "login" } } }); });
    },
    statusExclusao: function () { precisaConta(); return exec(function (c) { return c.rpc("az_status_exclusao"); }); },
    excluirConta: function (palavra) {
      var id = precisaConta();
      return exec(function (c) { return c.rpc("az_excluir_conta", { p_confirmacao: palavra }); }).then(function () {
        try {   // apaga também o que ficou guardado neste aparelho
          Object.keys(localStorage).forEach(function (k) { if (k.indexOf("u:" + id + ":") >= 0 || k === "azoth:bio:" + id) localStorage.removeItem(k); });
          sessionStorage.setItem("azoth:contaExcluida", "1");
        } catch (e) { /* segue */ }
        return cli.auth.signOut({ scope: "local" }).catch(function () {});
      });
    },
    atualizarPerfil: function (campos) {
      var id = precisaConta(), ok = {};
      ["username", "nome_completo", "signo", "avatar_url", "ranking_publico", "fuso", "notif_vidas", "notif_ofensiva", "notif_atualizacoes"].forEach(function (k) { if (campos[k] !== undefined) ok[k] = campos[k]; });
      return exec(function (c) { return c.from("profiles").update(ok).eq("id", id); }).then(carregarPerfil).then(function (p) { avisar({ tipo: "perfil" }); return p; });
    },

    /* ---------- progresso ---------- */
    save: {
      /* só grava na nuvem depois de ler com sucesso o save desta conta: assim uma falha de rede
         nunca faz um progresso vazio apagar o que já está salvo no servidor */
      ler: async function () {
        if (!sessao) return null;
        var uid = sessao.user.id;
        for (var t = 0; t < 3; t++) {
          try {
            var r = await exec(function (c) { return c.from("saves").select("data, ts").eq("user_id", uid).maybeSingle(); });
            saveLido = uid; return r ? r.data : null;
          } catch (e) { await new Promise(function (ok) { setTimeout(ok, 800 * (t + 1)); }); }
        }
        return null;
      },
      gravar: function (d) {
        if (!sessao || saveLido !== sessao.user.id) return Promise.resolve(false);
        var dados = limparSave(d);
        return exec(function (c) { return c.from("saves").upsert({ user_id: sessao.user.id, data: dados, ts: dados.ts || Date.now() }); })
          .then(function () { return true; }).catch(function (e) { console.warn("[azBackend] save", e); return false; });
      },
      apagar: function () { if (!sessao) return Promise.resolve(); return exec(function (c) { return c.from("saves").delete().eq("user_id", sessao.user.id); }).catch(function () {}); },
    },

    /* ---------- fórum ---------- */
    forum: {
      info: function () { return exec(function (c) { return c.rpc("az_forum_info"); }).then(function (d) { return (d && d[0]) || { membros: 0, posts: 0 }; }); },
      feed: function (ordem) { return exec(function (c) { return c.rpc("az_forum_feed", { p_ordem: ordem === "votados" ? "votados" : "recentes", p_limite: 100 }); }); },
      comentarios: function (postId) { return exec(function (c) { return c.rpc("az_forum_comentarios", { p_post: postId }); }); },
      publicar: function (p) {
        precisaConta();
        return exec(function (c) { return c.from("forum_posts").insert({ titulo: p.titulo, texto: p.texto, cat: p.cat, com: p.com || null, tags: p.tags || [] }).select("id").single(); });
      },
      comentar: function (postId, texto) { precisaConta(); return exec(function (c) { return c.from("forum_comments").insert({ post_id: postId, texto: texto }); }); },
      votar: function (postId, valor) {
        var id = precisaConta();
        return exec(function (c) {
          return valor ? c.from("forum_votes").upsert({ post_id: postId, user_id: id, valor: valor }) : c.from("forum_votes").delete().eq("post_id", postId).eq("user_id", id);
        });
      },
      salvar: function (postId, on) {
        var id = precisaConta();
        return exec(function (c) { return on ? c.from("forum_saved").upsert({ post_id: postId, user_id: id }) : c.from("forum_saved").delete().eq("post_id", postId).eq("user_id", id); });
      },
      excluir: function (postId) { precisaConta(); return exec(function (c) { return c.from("forum_posts").delete().eq("id", postId); }); },
      denunciar: function (postId, motivo) { var id = precisaConta(); return exec(function (c) { return c.from("forum_reports").insert({ post_id: postId, reporter_id: id, motivo: motivo }); }); },
    },

    /* ---------- ranking ---------- */
    ranking: {
      top: function (n) { return exec(function (c) { return c.rpc("az_ranking", { limite: n || 50 }); }); },
      minha: function () { if (!sessao) return Promise.resolve(null); return exec(function (c) { return c.rpc("az_minha_posicao"); }).then(function (d) { return (d && d[0]) || null; }); },
    },

    /* ---------- notificações ---------- */
    avisos: function () { return exec(function (c) { return c.from("avisos").select("id, titulo, corpo, criado_em").order("criado_em", { ascending: false }).limit(20); }); },
    push: {
      /* "nao-suportado" · "ios-instalar" (iPhone fora da Tela de Início) · "bloqueado" · "ativo" · "inativo" */
      estado: async function () {
        var ios = /iPad|iPhone|iPod/.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
        var instalado = (window.matchMedia && window.matchMedia("(display-mode: standalone)").matches) || navigator.standalone === true;
        if (!("serviceWorker" in navigator) || !("PushManager" in window) || !("Notification" in window)) return ios && !instalado ? "ios-instalar" : "nao-suportado";
        if (Notification.permission === "denied") return "bloqueado";
        try {
          var reg = await navigator.serviceWorker.getRegistration();
          var sub = reg && (await reg.pushManager.getSubscription());
          return sub && Notification.permission === "granted" ? "ativo" : "inativo";
        } catch (e) { return "inativo"; }
      },
      ativar: async function () {
        precisaConta();
        var chave = await exec(function (c) { return c.from("az_config").select("valor").eq("chave", "publica_vapid").maybeSingle(); });
        if (!chave || !chave.valor) throw new Error("As notificações ainda não foram configuradas no servidor (veja BACKEND.md).");
        var reg = await navigator.serviceWorker.register("sw.js");
        await navigator.serviceWorker.ready;
        var perm = await Notification.requestPermission();
        if (perm !== "granted") throw new Error(perm === "denied" ? "As notificações foram bloqueadas. Libere-as nas configurações do navegador para este site." : "Permissão não concedida.");
        var b64 = chave.valor.replace(/-/g, "+").replace(/_/g, "/"); b64 += "===".slice((b64.length + 3) % 4);
        var raw = atob(b64), bytes = new Uint8Array(raw.length); for (var i = 0; i < raw.length; i++) bytes[i] = raw.charCodeAt(i);
        var sub = (await reg.pushManager.getSubscription()) || (await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: bytes }));
        var j = sub.toJSON(), fuso = null;
        try { fuso = Intl.DateTimeFormat().resolvedOptions().timeZone || null; } catch (e) { /* segue */ }
        await exec(function (c) { return c.rpc("az_registrar_push", { p_endpoint: j.endpoint, p_p256dh: j.keys.p256dh, p_auth: j.keys.auth, p_fuso: fuso }); });
        return true;
      },
      desativar: async function () {
        var reg = await navigator.serviceWorker.getRegistration();
        var sub = reg && (await reg.pushManager.getSubscription());
        if (sub) { var ep = sub.endpoint; await sub.unsubscribe(); if (sessao) await exec(function (c) { return c.rpc("az_remover_push", { p_endpoint: ep }); }).catch(function () {}); }
        return true;
      },
    },

    /* ---------- funcionalidades ligadas/desligadas pelo administrador ---------- */
    funcoes: function () { return exec(function (c) { return c.from("az_funcoes").select("chave, ligado"); }); },

    /* ---------- painel do administrador (o servidor confere se a conta é admin) ---------- */
    admin: {
      resumo: function () { return exec(function (c) { return c.rpc("az_admin_resumo"); }); },
      usuarios: function (busca, limite, offset) { return exec(function (c) { return c.rpc("az_admin_usuarios", { p_busca: busca || "", p_limite: limite || 50, p_offset: offset || 0 }); }); },
      usuario: function (id) { return exec(function (c) { return c.rpc("az_admin_usuario", { p_id: id }); }); },
      definir: function (id, campos) { return exec(function (c) { return c.rpc("az_admin_definir", { p_id: id, p_campos: campos }); }); },
      funcao: function (chave, ligado) { return exec(function (c) { return c.rpc("az_admin_funcao", { p_chave: chave, p_ligado: !!ligado }); }); },
      posts: function () { return exec(function (c) { return c.rpc("az_admin_posts", { p_limite: 80 }); }); },
      denuncias: function (abertas) { return exec(function (c) { return c.rpc("az_admin_denuncias", { p_abertas: abertas !== false }); }); },
      moderar: function (tipo, id, acao) { return exec(function (c) { return c.rpc("az_admin_moderar", { p_tipo: tipo, p_id: id, p_acao: acao }); }); },
      certificados: function (busca) { return exec(function (c) { return c.rpc("az_admin_certificados", { p_busca: busca || "" }); }); },
      revogar: function (codigo, revogado) { return exec(function (c) { return c.rpc("az_admin_revogar", { p_codigo: codigo, p_revogado: !!revogado }); }); },
      aviso: function (titulo, corpo) { return exec(function (c) { return c.rpc("az_admin_aviso", { p_titulo: titulo, p_corpo: corpo }); }); },
      avisoApagar: function (id) { return exec(function (c) { return c.rpc("az_admin_aviso_apagar", { p_id: id }); }); },
      registro: function () { return exec(function (c) { return c.rpc("az_admin_registro", { p_limite: 150 }); }); },
    },

    /* ---------- certificados ---------- */
    certificados: {
      emitir: function (disciplina, titulo, nome) {
        precisaConta();
        return exec(function (c) { return c.rpc("az_emitir_certificado", { p_disciplina: disciplina, p_titulo: titulo, p_nome: nome }); }).then(function (d) { return (d && d[0]) || null; });
      },
      meus: function () { if (!sessao) return Promise.resolve([]); return exec(function (c) { return c.from("certificates").select("codigo, disciplina, titulo, nome_completo, emitido_em, revogado"); }); },
      verificar: function (codigo) { return exec(function (c) { return c.rpc("az_verificar_certificado", { p_codigo: codigo }); }).then(function (d) { return (d && d[0]) || null; }); },
    },
  };
})();

/* o save na conta passa a usar o Supabase quando a pessoa está logada;
   sem login (ou sem servidor) continua com a cópia que já existia */
(function () {
  var antigo = window.azNuvem, B = window.azBackend;
  if (!B.configurado) return;
  window.azNuvem = {
    ler: async function () { var e = await B.pronto(); if (e.logado) return B.save.ler(); return antigo ? antigo.ler() : null; },
    gravar: async function (d) { var e = B.estado(); if (e.logado) return B.save.gravar(d); return antigo ? antigo.gravar(d) : false; },
    apagar: async function () { var e = B.estado(); if (e.logado) return B.save.apagar(); return antigo ? antigo.apagar() : undefined; },
  };
})();
