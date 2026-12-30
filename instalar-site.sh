#!/usr/bin/env bash
# Instala o site estatico da UpDown (Caddy ou nginx) em um de dois ambientes:
#   previa (padrao): site.updown.com.br
#   producao:        updown.com.br, upsolution.com.br e updowntelecom.com.br (com e sem www)
# Repositorio: https://github.com/FelpLuis/siteprov
# Uso (como root, no console do servidor):
#   curl -fsSL https://raw.githubusercontent.com/FelpLuis/siteprov/main/instalar-site.sh -o /root/instalar-site.sh
#   bash /root/instalar-site.sh                      (previa)
#   AMBIENTE=producao bash /root/instalar-site.sh    (producao)
# Variaveis opcionais:
#   DOMINIO="dominio1 dominio2"  EMAIL=voce@updown.com.br  SEM_SSL=1
set -euo pipefail

AMBIENTE="${AMBIENTE:-previa}"
DESTINO_PRODUCAO="/var/www/updown-producao"
case "$AMBIENTE" in
  previa)
    DOMINIO="${DOMINIO:-site.updown.com.br}"
    NOME="site-updown"
    DESTINO="/var/www/site-updown" ;;
  producao)
    DOMINIO="${DOMINIO:-updown.com.br www.updown.com.br upsolution.com.br www.upsolution.com.br updowntelecom.com.br www.updowntelecom.com.br}"
    # nao pode comecar com "site-updown": versoes antigas deste script apagam do Caddyfile todo bloco com esse prefixo
    NOME="updown-producao"
    DESTINO="$DESTINO_PRODUCAO" ;;
  *) echo "ERRO: AMBIENTE deve ser previa ou producao (veio '$AMBIENTE')" >&2; exit 1 ;;
esac
read -ra DOMINIOS <<< "$DOMINIO"
EMAIL="${EMAIL:-}"
REPO="${REPO:-FelpLuis/siteprov}"
BRANCH="${BRANCH:-main}"
CONF="/etc/nginx/sites-available/$NOME"
SNIP_CENTRAL="/etc/nginx/snippets/$NOME-central.conf"

verde(){ printf '\033[32m%s\033[0m\n' "$*"; }
amarelo(){ printf '\033[33m%s\033[0m\n' "$*"; }
erro(){ printf '\033[31mERRO: %s\033[0m\n' "$*" >&2; exit 1; }

[ "$(id -u)" = 0 ] || erro "rode como root (sudo bash instalar-site.sh)"

aviso_central(){
  [ "${CENTRAL_SEM_TOKEN:-0}" = 1 ] || return 0
  amarelo ""
  amarelo "FALTA 1 PASSO para a Central do Assinante funcionar:"
  amarelo "  1) nano /etc/updown-central.env   -> preencha IXC_TOKEN=ID:TOKEN (token do usuario de API do IXC)"
  amarelo "  2) systemctl restart updown-central"
  amarelo "  3) teste: set -a; . /etc/updown-central.env; set +a; python3 /opt/updown-central/central_api.py --testar LOGIN_DE_UM_CLIENTE"
}
trap aviso_central EXIT

# 1. Quem esta usando as portas 80 e 443? (nginx ou caddy)
MODO=""
for p in 80 443; do
  dono=$(ss -ltnpH "sport = :$p" 2>/dev/null | grep -o 'users:(("[^"]*' | head -1 | sed 's/users:(("//' || true)
  case "$dono" in
    "") ;;
    nginx) MODO="${MODO:-nginx}" ;;
    caddy) MODO=caddy ;;
    *) erro "a porta $p esta com o processo '$dono'. O script sabe usar nginx ou caddy. Me mande a saida de: ss -ltnp | grep -E ':(80|443) '" ;;
  esac
done
MODO="${MODO:-nginx}"
echo "  Servidor web nas portas 80/443: $MODO"

# 2. Pacotes
export DEBIAN_FRONTEND=noninteractive
if [ "$MODO" = caddy ]; then
  verde "[1/5] Caddy ja esta rodando; ele cuida do HTTPS. Conferindo curl..."
  command -v curl >/dev/null || { apt-get update -qq; apt-get install -y -qq curl >/dev/null; }
else
  verde "[1/5] Instalando nginx, curl e certbot..."
  apt-get update -qq
  apt-get install -y -qq nginx curl certbot python3-certbot-nginx >/dev/null
fi

# 3. Baixa o site do GitHub
URL_TAR="${URL_TAR:-https://github.com/$REPO/archive/refs/heads/$BRANCH.tar.gz}"
verde "[2/5] Baixando o site de github.com/$REPO ($BRANCH)..."
TMP=$(mktemp -d)
curl -fsSL --max-time 300 "$URL_TAR" -o "$TMP/site.tar.gz" || erro "nao consegui baixar $URL_TAR. Verifique a saida do servidor para a internet."
tar -xzf "$TMP/site.tar.gz" -C "$TMP"
ORIGEM=$(find "$TMP" -mindepth 2 -maxdepth 2 -type d -name site | head -1)
[ -n "$ORIGEM" ] && [ -f "$ORIGEM/index.html" ] || erro "o repositorio nao tem a pasta site/ com index.html"
echo "  $(find "$ORIGEM" -type f | wc -l) arquivos ($(du -sh "$ORIGEM" | cut -f1))"

verde "  Instalando em $DESTINO..."
if [ -d "$DESTINO" ]; then
  mv "$DESTINO" "${DESTINO}.anterior-$(date +%Y%m%d-%H%M%S)"
fi
mkdir -p "$DESTINO"
cp -a "$ORIGEM/." "$DESTINO/"
rm -f "$DESTINO/.htaccess"   # so vale para Apache

# 3b. Central do Assinante (servico que conversa com o IXC; o token fica so neste servidor)
CENTRAL_SRC="$(dirname "$ORIGEM")/central/central_api.py"
ENVF="/etc/updown-central.env"
PORTA_CENTRAL=8797
if [ "$AMBIENTE" = previa ] && [ -d "$DESTINO_PRODUCAO" ] && [ -f "$ENVF" ]; then
  # um servico so (um registro de pagamentos): depois que a producao existe, a previa apenas o usa
  PORTA_CENTRAL=$(grep -E '^CENTRAL_PORTA=[0-9]+$' "$ENVF" | tail -1 | cut -d= -f2 || true)
  PORTA_CENTRAL="${PORTA_CENTRAL:-8797}"
  amarelo "  Servico da Central mantido como esta: ele e da producao (atualize com AMBIENTE=producao)."
elif [ -f "$CENTRAL_SRC" ] && command -v python3 >/dev/null; then
  verde "  Instalando o servico da Central do Assinante..."
  mkdir -p /opt/updown-central
  install -m 644 "$CENTRAL_SRC" /opt/updown-central/central_api.py
  if [ ! -f "$ENVF" ]; then
    ( umask 077; printf 'IXC_URL=https://ixc.updown.com.br\nIXC_TOKEN=\n' > "$ENVF" )
  fi
  chown root:root "$ENVF"; chmod 600 "$ENVF"
  # porta local do servico: usa a do arquivo; se outro programa ja estiver nela, escolhe uma livre
  systemctl stop updown-central 2>/dev/null || true
  PORTA_CENTRAL=$(grep -E '^CENTRAL_PORTA=[0-9]+$' "$ENVF" | tail -1 | cut -d= -f2 || true)
  PORTA_CENTRAL="${PORTA_CENTRAL:-8797}"
  porta_ocupada(){ [ -n "$(ss -ltnH "sport = :$1" 2>/dev/null)" ]; }
  if porta_ocupada "$PORTA_CENTRAL"; then
    amarelo "  A porta $PORTA_CENTRAL ja esta em uso por outro programa; procurando uma livre..."
    for p in $(seq 8797 8899); do
      if ! porta_ocupada "$p"; then PORTA_CENTRAL=$p; break; fi
    done
  fi
  if grep -qE '^CENTRAL_PORTA=' "$ENVF"; then
    sed -i "s/^CENTRAL_PORTA=.*/CENTRAL_PORTA=$PORTA_CENTRAL/" "$ENVF"
  else
    printf 'CENTRAL_PORTA=%s\n' "$PORTA_CENTRAL" >> "$ENVF"
  fi
  echo "  Servico da Central na porta local $PORTA_CENTRAL"
  cat > /etc/systemd/system/updown-central.service <<'UNIT'
[Unit]
Description=UpDown - Central do Assinante (ponte com o IXC)
After=network-online.target
Wants=network-online.target

[Service]
EnvironmentFile=/etc/updown-central.env
ExecStart=/usr/bin/python3 /opt/updown-central/central_api.py
DynamicUser=yes
StateDirectory=updown-central
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload
  systemctl enable -q updown-central
  systemctl restart updown-central
  sleep 2
  if curl -s --max-time 5 "http://127.0.0.1:$PORTA_CENTRAL/api/central/saude" | grep -q '"configurado"'; then
    echo "  Servico da Central respondendo."
  else
    amarelo "  O servico da Central nao respondeu. Veja: journalctl -u updown-central -n 20 --no-pager"
  fi
  if grep -q '^IXC_TOKEN=$' "$ENVF"; then
    CENTRAL_SEM_TOKEN=1
  fi
fi
rm -rf "$TMP"
chown -R root:root "$DESTINO"
find "$DESTINO" -type d -exec chmod 755 {} +
find "$DESTINO" -type f -exec chmod 644 {} +

# ---------- Cabecalhos de seguranca (PCI-DSS v4.0.1 6.4.3 / 11.6.1) ----------
# HSTS e CSP minima no site todo. Na /central (pagina de pagamento com o Silent
# Order Post da Cielo):
#  - aplicado ja: frame-ancestors 'none' (anti-clickjacking), base-uri, object-src;
#  - Report-Only: allowlist completa de scripts. Cada violacao vai para o journal
#    (journalctl -u updown-central | grep csp:). Sem violacoes inesperadas por
#    alguns dias, rode o instalador com CSP_FORCAR=1 para passar a bloquear.
# Os hashes 'sha256-...' sao dos <script> inline de site/central/index.html:
# mudou o HTML, recalcule (ver README).
HSTS="max-age=31536000"
CSP_SITE="base-uri 'self'; object-src 'none'"
CSP_CENTRAL="frame-ancestors 'none'; base-uri 'self'; object-src 'none'"
CIELO="https://www.pagador.com.br https://transactionsandbox.pagador.com.br"
CSP_CENTRAL_RO="default-src 'self'; \
script-src 'self' 'wasm-unsafe-eval' \
'sha256-rLySsihhHgUKXZ5WrdcxvxF3gHs938oeCWcj9eCrczQ=' 'sha256-QzWFZi+FLIx23tnm9SBU4aEgx4x8DsuASP07mfqol/c=' \
'sha256-U7a72oKuFFz8D7GUHLA1NZ0ciymHmDOc9T9aVDg2rWU=' 'sha256-Q2BPg90ZMplYY+FSdApNErhpWafg2hcRRbndmvxuL/Q=' \
'sha256-BF0290pkb3jxQsE7z00xR8Imp8X34FLC88L0lkMnrGw=' 'sha256-+b+NUYvjYMDbFe77EB3ypJ0YQ/MiSq32I6KWqQDRFVA=' \
'sha256-VuCOpBO1UTAV9G4x9wsf6KskRufmbgsXeT74L4N5Wdo=' 'sha256-iw9rAvxsrE9kxWa7m1twZMOstvt1ZO0AzWcSZovdBf8=' \
$CIELO https://www.googletagmanager.com https://*.google-analytics.com https://vlibras.gov.br https://*.vlibras.gov.br https://opasuite.updown.com.br; \
style-src 'self' 'unsafe-inline' https://fonts.googleapis.com https://vlibras.gov.br https://opasuite.updown.com.br; \
font-src 'self' data: https://fonts.gstatic.com https://vlibras.gov.br; \
img-src 'self' data: blob: https:; \
media-src 'self' blob: https://vlibras.gov.br https://opasuite.updown.com.br; \
connect-src 'self' $CIELO https://www.googletagmanager.com https://*.google-analytics.com https://*.analytics.google.com https://vlibras.gov.br https://*.vlibras.gov.br https://opasuite.updown.com.br wss://opasuite.updown.com.br; \
frame-src https://www.googletagmanager.com https://opasuite.updown.com.br; \
worker-src 'self' blob:; \
form-action 'self' $CIELO; \
base-uri 'self'; object-src 'none'; frame-ancestors 'none'; \
report-uri /api/central/csp-report"
if [ "${CSP_FORCAR:-0}" = 1 ]; then CSP_CENTRAL="$CSP_CENTRAL_RO"; CSP_CENTRAL_RO=""; fi
# Linha extra do Caddy (vazia quando CSP_FORCAR=1)
CADDY_RO=""
[ -n "$CSP_CENTRAL_RO" ] && CADDY_RO="		Content-Security-Policy-Report-Only \"$CSP_CENTRAL_RO\""

# A previa fica fora dos buscadores
CADDY_NOINDEX=""; NGINX_NOINDEX=""
if [ "$AMBIENTE" = previa ]; then
  CADDY_NOINDEX='		X-Robots-Tag "noindex, nofollow"'
  NGINX_NOINDEX='    add_header X-Robots-Tag "noindex, nofollow" always;'
fi

mostra_dns(){
  local d ip
  IP_PUB=$(curl -s4 --max-time 8 https://api.ipify.org || true)
  echo "  IP publico deste servidor: ${IP_PUB:-?}"
  for d in "${DOMINIOS[@]}"; do
    ip=$(getent ahostsv4 "$d" | awk 'NR==1{print $1}' || true)
    printf '  %-28s aponta para %s\n' "$d" "${ip:-(ainda nao resolve)}"
  done
}

# ---------- Modo Caddy (servidor do NIA) ----------
if [ "$MODO" = caddy ]; then
  # descobre o Caddyfile em uso
  CADDYFILE="${CADDYFILE:-}"
  if [ -z "$CADDYFILE" ]; then
    CADDYFILE=$(systemctl cat caddy 2>/dev/null | grep -o -- '--config [^ ]*' | head -1 | awk '{print $2}')
    CADDYFILE="${CADDYFILE:-/etc/caddy/Caddyfile}"
  fi
  if ! systemctl is-active --quiet caddy || [ ! -f "$CADDYFILE" ]; then
    erro "o caddy nao esta rodando como servico do sistema com $CADDYFILE (pode estar em Docker). Me mande a saida de: systemctl status caddy --no-pager; ps aux | grep -i [c]addy"
  fi
  verde "[3/5] Adicionando $AMBIENTE ($DOMINIO) ao Caddy ($CADDYFILE)..."
  BKP="$CADDYFILE.bkp-$(date +%Y%m%d-%H%M%S)"
  cp -a "$CADDYFILE" "$BKP"
  echo "  Copia de seguranca: $BKP"
  NOVO=$(mktemp)
  # remove bloco antigo deste script (se existir) e acrescenta o novo
  awk -v n="$NOME" 'index($0,"# >>> " n " ")==1{f=1} !f{print} $0=="# <<< " n{f=0}' "$CADDYFILE" > "$NOVO"
  for d in "${DOMINIOS[@]}"; do
    if grep -qE "^[[:space:]]*([^#[:space:]]+,[[:space:]]*)*(https?://)?${d//./\\.}([:, ]|\{|$)" "$NOVO"; then
      rm -f "$NOVO"
      erro "o $CADDYFILE ja tem outro bloco para $d. Remova esse bloco ou me mande o arquivo."
    fi
  done
  cat >> "$NOVO" <<EOF

# >>> $NOME (gerado por instalar-site.sh - github.com/$REPO)
$(IFS=,; echo "${DOMINIOS[*]}" | sed 's/,/, /g') {
	root * $DESTINO
	encode zstd gzip

	# /planos/ -> /planos
	@barraFinal path_regexp barra ^/(.+)/\$
	redir @barraFinal /{re.barra.1} 301

	# logos .png que nao existem: entrega a versao .webp
	@pngFalta {
		path_regexp png ^/images/(grade|canais)/(.+)\\.png\$
		not file
	}
	rewrite @pngFalta /images/{re.png.1}/{re.png.2}.webp

	# /planos -> /planos/index.html
	try_files {path} {path}/index.html {path}.html

	@oculto path_regexp oculto /\\.
	respond @oculto 404

	# _astro/ fica 1 ano no navegador: ao editar um arquivo dali, troque o nome dele (e as referencias)
	header /_astro/* Cache-Control "public, max-age=31536000, immutable"
	@estatico path *.webp *.png *.jpg *.jpeg *.svg *.ico *.mp4 *.pdf
	header @estatico Cache-Control "public, max-age=2592000"
	header {
		X-Content-Type-Options nosniff
		Referrer-Policy strict-origin-when-cross-origin
		Strict-Transport-Security "$HSTS"
$CADDY_NOINDEX
	}
	# /central = pagina de pagamento (Cielo): CSP propria; o resto do site, a minima
	@central path /central /central/ /central/index.html
	@naoCentral not path /central /central/ /central/index.html
	header @naoCentral Content-Security-Policy "$CSP_SITE"
	header @central {
		Content-Security-Policy "$CSP_CENTRAL"
		X-Frame-Options DENY
$CADDY_RO
	}

	# Central do Assinante: /api/central -> servico local
	reverse_proxy /api/central/* 127.0.0.1:$PORTA_CENTRAL

	file_server
}
# <<< $NOME
EOF
  if ! caddy validate --config "$NOVO" --adapter caddyfile >/tmp/caddy-validate.log 2>&1; then
    tail -15 /tmp/caddy-validate.log; rm -f "$NOVO"
    erro "a configuracao nova do Caddy nao passou na validacao (nada foi alterado)."
  fi
  cat "$NOVO" > "$CADDYFILE"; rm -f "$NOVO"
  if ! systemctl reload caddy; then
    cp -a "$BKP" "$CADDYFILE"; systemctl reload caddy || true
    erro "o reload do Caddy falhou; restaurei o Caddyfile anterior. Veja: journalctl -u caddy -n 30 --no-pager"
  fi

  verde "[4/5] Conferindo DNS..."
  mostra_dns

  verde "[5/5] Testando (o Caddy emite o HTTPS sozinho; pode levar ~1 min)..."
  falhou=0; pendentes=""; tentativas=18   # espera total, somando todos os dominios
  for d in "${DOMINIOS[@]}"; do
    while :; do
      cod=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 --resolve "$d:443:127.0.0.1" "https://$d/" || true)
      [ "$cod" = 200 ] && break
      [ "$tentativas" -gt 0 ] || break
      tentativas=$((tentativas-1)); sleep 5
    done
    if [ "$cod" != 200 ]; then pendentes="$pendentes $d"; continue; fi
    verde "  https://$d"
    for pg in / /planos /apps /empresa /sobre /contato /manual-do-cliente /trabalhe-conosco /images/logo.webp /images/grade/sbt.png; do
      cod=$(curl -s -o /dev/null -w '%{http_code}' --resolve "$d:443:127.0.0.1" "https://$d$pg" || true)
      printf '  %-22s %s\n' "$pg" "$cod"; [ "$cod" = 200 ] || falhou=1
    done
  done
  [ $falhou = 0 ] || erro "alguma pagina nao respondeu 200 (veja acima)"
  if [ -z "$pendentes" ]; then
    verde "Pronto: $AMBIENTE no ar em $DOMINIO"
  else
    amarelo "  Configurado, mas ainda sem certificado:$pendentes"
    amarelo "  Confira: esses dominios -> IP publico, portas 80/443 liberadas ate este servidor."
    amarelo "  Log: journalctl -u caddy -n 40 --no-pager"
    amarelo "  Assim que o DNS propagar, o Caddy tenta de novo sozinho (nao precisa rodar o script)."
  fi
  exit 0
fi
# ---------- Modo nginx ----------

# 4. Site no nginx (nao mexe nos outros sites do servidor)
LISTEN6=""; [ -s /proc/net/if_inet6 ] && LISTEN6="    listen [::]:80;"
verde "[3/5] Configurando o nginx para $DOMINIO..."
if [ -f "$CONF" ] && grep -q 'managed by Certbot' "$CONF"; then
  amarelo "  $CONF ja tem HTTPS do certbot; mantendo a configuracao atual (so os arquivos foram trocados)."
else
cat > "$CONF" <<EOF
server {
    listen 80;
$LISTEN6
    server_name $DOMINIO;

    root $DESTINO;
    index index.html;
    charset utf-8;

    # /planos, /planos/ e /planos/index.html servem a mesma pagina
    # Central do Assinante: /api/central -> servico local
    location /api/central/ {
        proxy_pass http://127.0.0.1:$PORTA_CENTRAL;
        proxy_set_header X-Forwarded-For \$remote_addr;
    }

    location / {
        try_files \$uri \$uri/index.html \$uri.html =404;
    }

    # /central = pagina de pagamento (Cielo): CSP propria. add_header dentro de
    # location substitui os do server, por isso o snippet repete os comuns.
    location = /central {
        try_files /central/index.html =404;
        include $SNIP_CENTRAL;
    }
    location ^~ /central/ {
        try_files \$uri \$uri/index.html =404;
        include $SNIP_CENTRAL;
    }
    location ~ ^/(.+)/\$ {
        return 301 /\$1\$is_args\$args;
    }

    # logos .png que nao existem no original: entrega a versao .webp
    location ~ ^/images/(?<pasta>grade|canais)/(?<nome>.+)\.png\$ {
        expires 30d;
        try_files \$uri /images/\$pasta/\$nome.webp =404;
    }

    # scripts do Astro tem hash no nome: cache longo
    location /_astro/ {
        expires 1y;
        add_header Cache-Control "public, immutable";
        try_files \$uri =404;
    }
    location ~* \.(webp|png|jpe?g|svg|ico|mp4|pdf)\$ {
        expires 30d;
        add_header Cache-Control "public";
        try_files \$uri =404;
    }

    location ~ /\. { deny all; }

    gzip on;
    gzip_types text/plain text/css application/javascript image/svg+xml;

    add_header X-Content-Type-Options nosniff always;
    add_header Referrer-Policy strict-origin-when-cross-origin always;
    add_header Strict-Transport-Security "$HSTS" always;
    add_header Content-Security-Policy "$CSP_SITE" always;
$NGINX_NOINDEX
}
EOF
fi
# Cabecalhos da /central num arquivo a parte, regravado a cada instalacao
# (inclusive quando o certbot ja cuida do $CONF e ele nao e reescrito).
install -d /etc/nginx/snippets
{
  echo "add_header X-Content-Type-Options nosniff always;"
  echo "add_header Referrer-Policy strict-origin-when-cross-origin always;"
  echo "add_header Strict-Transport-Security \"$HSTS\" always;"
  echo "add_header X-Frame-Options DENY always;"
  echo "add_header Content-Security-Policy \"$CSP_CENTRAL\" always;"
  if [ -n "$CSP_CENTRAL_RO" ]; then echo "add_header Content-Security-Policy-Report-Only \"$CSP_CENTRAL_RO\" always;"; fi
} > "$SNIP_CENTRAL"
if ! grep -qF "$SNIP_CENTRAL" "$CONF"; then
  amarelo "  ATENCAO: $CONF (feito pelo certbot) nao inclui os cabecalhos de seguranca da /central."
  amarelo "  No bloco 'server' da porta 443, antes de 'location /', acrescente:"
  amarelo '      location = /central { try_files /central/index.html =404; include '"$SNIP_CENTRAL"'; }'
  amarelo '      location ^~ /central/ { try_files $uri $uri/index.html =404; include '"$SNIP_CENTRAL"'; }'
  amarelo '      add_header Strict-Transport-Security "'"$HSTS"'" always;'
  amarelo "  e rode: nginx -t && systemctl reload nginx"
fi
ln -sf "$CONF" "/etc/nginx/sites-enabled/$NOME"
nginx -t
systemctl enable --now nginx >/dev/null 2>&1 || true
systemctl reload nginx 2>/dev/null || nginx -s reload 2>/dev/null || nginx

# 5. Teste local
verde "[4/5] Testando as paginas no proprio servidor..."
falhou=0
for pg in / /planos /apps /empresa /sobre /contato /manual-do-cliente /trabalhe-conosco /_astro/ /images/logo.webp /images/grade/sbt.png; do
  [ "$pg" = "/_astro/" ] && continue
  cod=$(curl -s -o /dev/null -w '%{http_code}' -H "Host: ${DOMINIOS[0]}" "http://127.0.0.1$pg")
  printf '  %-22s %s\n' "$pg" "$cod"
  [ "$cod" = 200 ] || falhou=1
done
[ $falhou = 0 ] || erro "alguma pagina nao respondeu 200 (veja acima)"

# 6. HTTPS
if [ "${SEM_SSL:-0}" = 1 ]; then
  amarelo "[5/5] SEM_SSL=1: pulando o certificado. Site em http://$DOMINIO"
  exit 0
fi
verde "[5/5] Gerando certificado HTTPS (Let's Encrypt)..."
mostra_dns
CB_DOM=()
for d in "${DOMINIOS[@]}"; do
  if getent ahostsv4 "$d" >/dev/null; then CB_DOM+=(-d "$d"); fi
done
if [ ${#CB_DOM[@]} = 0 ]; then
  amarelo "  O DNS ainda nao propagou. Crie o registro A e rode o mesmo comando de novo"
  exit 0
fi
amarelo "  O certificado so sai se todos os dominios acima ja chegarem neste servidor (portas 80 e 443)."
if [ -n "$EMAIL" ]; then CB_MAIL=(--email "$EMAIL"); else CB_MAIL=(--register-unsafely-without-email); fi
certbot --nginx "${CB_DOM[@]}" --non-interactive --agree-tos --redirect "${CB_MAIL[@]}"
systemctl reload nginx 2>/dev/null || nginx -s reload 2>/dev/null || nginx
verde "Pronto: $AMBIENTE no ar em $DOMINIO"
