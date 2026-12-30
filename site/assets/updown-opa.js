/* UPDOWN — tela inicial do webchat Opa Suite.
   No site pede Nome e Telefone; na Central do Assinante (cliente logado) usa os dados do cadastro.
   O chat do Opa roda num iframe de outro domínio, que não aceita dados da página: por isso a
   conversa é aberta aqui, pelo mesmo socket que o iframe usa, e o iframe continua a mesma sessão. */
(function () {
  'use strict';
  var KEY = 'updown-webchat-contato';
  var OPA = 'https://opasuite.updown.com.br';
  var CANAL = '6abd624bfe49f085ce460eb5';                // o mesmo do opa.init nas páginas
  var K_SESSAO = 'opa-widget-session:' + CANAL, K_ATIVO = 'opa-widget-active:' + CANAL;   // chaves do próprio widget
  var ESPERA = 12000;

  function mask(v) {
    var d = v.replace(/\D/g, '').slice(0, 11);
    if (d.length <= 2) return d.length ? '(' + d : '';
    if (d.length <= 6) return '(' + d.slice(0, 2) + ') ' + d.slice(2);
    if (d.length <= 10) return '(' + d.slice(0, 2) + ') ' + d.slice(2, 6) + '-' + d.slice(6);
    return '(' + d.slice(0, 2) + ') ' + d.slice(2, 7) + '-' + d.slice(7);
  }
  function load() { try { return JSON.parse(localStorage.getItem(KEY) || '{}'); } catch (e) { return {}; } }
  function save(o) { try { localStorage.setItem(KEY, JSON.stringify(o)); } catch (e) { /* modo privado */ } }

  function ler(k) { try { return localStorage.getItem(k); } catch (e) { return null; } }

  function carregaIo() {
    if (window.io) return Promise.resolve();
    return new Promise(function (ok, falha) {
      var s = document.createElement('script');
      s.src = OPA + '/socket.io/socket.io.min.js'; s.onload = ok; s.onerror = falha;
      document.head.appendChild(s);
    });
  }

  /* Abre o atendimento já com os dados. Se já houver um em andamento, não manda nada.
     Sempre termina: em falha, o chat do Opa abre do jeito padrão. */
  function iniciar(nome, msg) {
    return carregaIo().then(function () {
      return new Promise(function (fim) {
        var q = { opa_tipo: 'page', opa_token: CANAL, opa_embed: 'true' }, sessao = ler(K_SESSAO), enviado = false;
        if (sessao) q.opa_session = sessao;
        var sk = window.io(OPA + '/webchat', { query: q, transports: ['websocket'], forceNew: true, reconnection: false });
        var t = setTimeout(pronto, ESPERA);
        function pronto() { clearTimeout(t); sk.disconnect(); fim(); }
        sk.on('opa_session', function (v) { try { localStorage.setItem(K_SESSAO, v); } catch (e) { /* modo privado */ } });
        sk.on('customer-service-status', function (d) {
          if (enviado) { if (d.status === 'in-chat') pronto(); return; }
          if ((d.status !== 'can-open' && d.status !== 'finished') || (d.login && d.login.allowed === false)) return pronto();
          enviado = true;
          sk.emit('mensagem', '', '', { tipo: 'texto', conteudo: msg, dadosLogin: { nomeUsuario: nome } });
        });
        sk.on('Message', function () { if (enviado) pronto(); });
        sk.on('connect_error', pronto);
        sk.on('error', pronto);
      });
    }).catch(function () { /* sem o socket: segue para o chat padrão */ });
  }

  var CSS = '' +
    '.ud-chat{position:fixed;right:20px;bottom:20px;z-index:100000;width:380px;max-width:calc(100vw - 40px);max-height:calc(100vh - 40px);overflow:auto;border-radius:18px;background:#F4F6FF;box-shadow:0 30px 70px -20px rgba(11,6,86,.55),0 0 0 1px rgba(0,4,255,.18);font-family:Inter,system-ui,sans-serif}' +
    '.ud-chat header{display:flex;align-items:center;justify-content:space-between;padding:6px 8px 6px 16px;background:linear-gradient(135deg,#0004FF,#110170);border-bottom:2px solid #00CEFF;color:#fff;font:700 15px "Space Grotesk",Inter,sans-serif}' +
    '.ud-chat header button{width:40px;height:40px;border:0;background:none;color:#fff;font-size:22px;line-height:1;cursor:pointer}' +
    '.ud-wc{box-sizing:border-box;width:100%;padding:16px 18px;font-family:Inter,system-ui,sans-serif;text-align:left;color:#110170}' +
    '.ud-wc *{box-sizing:border-box}' +
    '.ud-wc h3{margin:0;font:700 18px/1.2 "Space Grotesk",Inter,sans-serif;color:#110170}' +
    '.ud-wc p{margin:4px 0 2px;font-size:13px;line-height:1.4;color:#3B3F7A}' +
    '.ud-wc label{display:block;margin-top:10px;font-size:12.5px;font-weight:700;color:#110170}' +
    '.ud-wc input{display:block;width:100%;height:44px;margin:5px 0 0;padding:0 12px;border:1.5px solid #C9CFF5;border-radius:12px;background:#fff;font:500 15px Inter,system-ui,sans-serif;color:#110170;outline:none;text-transform:none}' +
    '.ud-wc input:focus{border-color:#0004FF;box-shadow:0 0 0 3px rgba(0,4,255,.15)}' +
    '.ud-wc input[aria-invalid="true"]{border-color:#C8102E}' +
    '.ud-wc .ud-err{font-size:12px;line-height:1.3;color:#C8102E}.ud-wc .ud-err:not(:empty){margin-top:4px}' +
    '.ud-wc button{width:100%;height:46px;margin-top:14px;border:0;border-radius:12px;background:linear-gradient(135deg,#2F7BFF,#0004FF);color:#fff;font:800 15px Inter,system-ui,sans-serif;cursor:pointer;box-shadow:0 12px 24px -12px #0004FF}' +
    '.ud-wc button[disabled]{opacity:.7;cursor:progress}' +
    '.ud-wc .ud-id{display:flex;align-items:center;gap:8px;margin-top:8px;padding:8px 10px;border-radius:10px;background:#E8F7EE;color:#0B5A2A;font-size:12.5px;font-weight:700}';

  var painel = null, liberado = false;

  function botaoOpa() { return document.querySelector('#opa-widget-root .opa-widget-button'); }
  function fechar() {
    if (!painel) return;
    painel.remove(); painel = null;
    var b = botaoOpa(); if (b) b.focus();
  }
  function abrirOpa() {
    fechar();
    // iframe de uma conversa anterior: recarrega para pegar a nova
    var fr = document.querySelector('#opa-widget-root .opa-widget-frame');
    if (fr) fr.src = fr.src;
    var b = botaoOpa();
    liberado = true;
    if (b) b.click();
    liberado = false;
  }

  function abrirPainel() {
    if (painel) painel.remove();
    if (!document.getElementById('ud-wc-css')) {
      var st = document.createElement('style'); st.id = 'ud-wc-css'; st.textContent = CSS; document.head.appendChild(st);
    }
    var logado = !!window.UpDownCentralContato;
    painel = document.createElement('div');
    painel.className = 'ud-chat';
    painel.setAttribute('role', 'dialog');
    painel.setAttribute('aria-label', 'Atendimento UPDOWN');
    painel.innerHTML = '<header><span>Atendimento UPDOWN</span><button type="button" aria-label="Fechar">×</button></header>' +
      '<form class="ud-wc" novalidate><h3>Fale com a UPDOWN</h3>' +
      (logado ? '<div class="ud-id"></div>' :
        '<p>Informe seus dados para começarmos.</p>' +
        '<label for="ud-wc-nome">Nome</label><input id="ud-wc-nome" name="nome" autocomplete="name" placeholder="Seu nome" required aria-describedby="ud-wc-nome-err">' +
        '<div class="ud-err" id="ud-wc-nome-err" aria-live="polite"></div>' +
        '<label for="ud-wc-tel">Telefone / WhatsApp</label><input id="ud-wc-tel" name="telefone" type="tel" inputmode="tel" autocomplete="tel" placeholder="(13) 99999-9999" required aria-describedby="ud-wc-tel-err">' +
        '<div class="ud-err" id="ud-wc-tel-err" aria-live="polite"></div>') +
      '<button type="submit">Iniciar atendimento</button></form>';
    document.body.appendChild(painel);
    painel.querySelector('header button').addEventListener('click', fechar);
    painel.addEventListener('keydown', function (e) { if (e.key === 'Escape') fechar(); });

    var f = painel.querySelector('form'), nome = f.querySelector('#ud-wc-nome'), tel = f.querySelector('#ud-wc-tel'), bt = f.querySelector('button');
    if (logado) {
      f.querySelector('.ud-id').textContent = '✓ ' + window.UpDownCentralContato.nome + ' · cliente nº ' + window.UpDownCentralContato.id;
      bt.focus();
    } else {
      var prev = load();
      if (prev.nome) nome.value = prev.nome;
      if (prev.telefone) tel.value = mask(prev.telefone);
      tel.addEventListener('input', function () { tel.value = mask(tel.value); });
      (nome.value ? tel : nome).focus();
    }

    function err(el, msg) {
      el.setAttribute('aria-invalid', msg ? 'true' : 'false');
      f.querySelector('#' + el.id + '-err').textContent = msg;
      return !msg;
    }
    f.addEventListener('submit', function (e) {
      e.preventDefault();
      var c = window.UpDownCentralContato, n, msg;
      if (!!c !== logado) return abrirPainel();          // entrou ou saiu da Central com o painel aberto
      if (c) {
        n = c.nome;
        msg = 'Olá! Estou na Central do Assinante da UPDOWN.\nNome: ' + n + (c.telefone ? '\nTelefone: ' + mask(c.telefone) : '') +
          '\nCliente IXC nº ' + c.id + (c.documento ? '\nDocumento: ' + c.documento : '') + (c.contratos ? '\nContrato(s): ' + c.contratos : '');
      } else {
        n = nome.value.trim();
        var d = tel.value.replace(/\D/g, '');
        var okNome = err(nome, n.length < 2 ? 'Digite seu nome.' : ''), okTel = err(tel, d.length < 10 ? 'Digite o telefone com DDD.' : '');
        if (!okNome || !okTel) return;
        save({ nome: n, telefone: d });
        msg = 'Olá! Vim pelo site da UPDOWN.\nNome: ' + n + '\nTelefone: ' + mask(d);
      }
      bt.disabled = true; bt.textContent = 'Conectando...';
      iniciar(n, msg).then(abrirOpa);
    });
  }

  window.UpDownOpaPatch = function (opa) {
    if (!opa || opa.__ud) return;
    opa.__ud = true;
    document.addEventListener('click', function (e) {
      if (liberado || ler(K_ATIVO) === '1' || !e.target.closest || !e.target.closest('#opa-widget-root .opa-widget-button')) return;
      e.preventDefault(); e.stopPropagation();
      abrirPainel();
    }, true);
  };
})();
