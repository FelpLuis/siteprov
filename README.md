# siteprov — Site da UpDown Internet

Site institucional da **UpDown Internet**, publicado em dois ambientes no mesmo servidor:

| Ambiente | Endereços | Comando no servidor |
|---|---|---|
| **Prévia** | https://site.updown.com.br (fora dos buscadores) | `bash /root/instalar-site.sh` |
| **Produção** | https://updown.com.br, https://upsolution.com.br, https://updowntelecom.com.br (com e sem `www`) | `AMBIENTE=producao bash /root/instalar-site.sh` |

É um site estático, gerado com Astro. Não usa PHP nem banco de dados: o servidor só precisa entregar arquivos. Hospedado no servidor do projeto NIA (**UPT-UBUNTU01**), atrás do **Caddy**.

Origem da cópia: `https://chore-ajustess.updown-site.pages.dev` (Cloudflare Pages), em 12/11/2026.

## Estrutura

```
siteprov/
├── instalar-site.sh      # instala/atualiza o site no servidor (nginx + HTTPS)
└── site/                 # arquivos publicados (raiz do site)
    ├── index.html        # página inicial
    ├── planos/  apps/  empresa/  sobre/  contato/
    ├── manual-do-cliente/  trabalhe-conosco/     # cada página em pasta/index.html
    ├── _astro/           # scripts gerados pelo Astro
    ├── images/  banners/ # imagens e vídeo do banner
    ├── documentos/       # contrato Anatel (PDF)
    └── .htaccess         # só para hospedagem Apache (cPanel); o nginx ignora
```

## Páginas

| Endereço | Conteúdo |
|---|---|
| `/` | Página inicial |
| `/planos` | Planos de internet |
| `/apps` | Pacotes de TV e apps |
| `/empresa` | Soluções para empresas (B2B) |
| `/sobre` | Sobre a UpDown |
| `/contato` | Contato |
| `/manual-do-cliente` | Manual do cliente |
| `/trabalhe-conosco` | Trabalhe conosco |
| `/central` | Central do Assinante (login, faturas, Pix, cartão, contratos, consumo) — ver `central/README.md` |

## Publicar no servidor (primeira vez)

O servidor é acessado pelo **console do Proxmox**. Não é preciso SCP: o servidor baixa o site direto deste repositório.

### 1. DNS

No cPanel da HostGator, em **Editor de Zona** → `updown.com.br`, crie:

| Tipo | Nome | Valor | TTL |
|---|---|---|---|
| A | `site` | IP público do servidor | 300 |

Para a **produção**, nas zonas `updown.com.br`, `upsolution.com.br` e `updowntelecom.com.br`, aponte `@` (o próprio domínio) e `www` para o IP público do servidor. Antes de trocar:

- **não** altere os registros MX nem `mail` (e-mail);
- `ftp`, `webmail` e outros que sejam CNAME do domínio principal vão junto com ele: troque-os antes por registros A com o IP atual da HostGator;
- `www.updowntelecom.com.br` é CNAME para o Cloudflare Pages: apague o CNAME e crie o registro A;
- `upsolution.com.br` hoje mostra o site da Up Solution, que sai do ar nesse endereço.

Se o servidor estiver atrás de NAT, as portas **80** e **443** desse IP precisam chegar até ele (o certificado HTTPS depende da porta 80).

### 2. Instalar

No console do servidor, como root:

```bash
curl -fsSL https://raw.githubusercontent.com/FelpLuis/siteprov/main/instalar-site.sh -o /root/instalar-site.sh
EMAIL=comercial@updown.com.br bash /root/instalar-site.sh
```

O script:

1. vê quem está nas portas 80/443: **Caddy** (caso do UPT-UBUNTU01) ou nginx;
2. baixa a pasta `site/` deste repositório e copia para `/var/www/site-updown` (prévia) ou `/var/www/updown-producao` (produção);
3. **Caddy:** acrescenta o bloco do ambiente ao Caddyfile (entre os marcadores `# >>> site-updown` ou `# >>> updown-producao` e o `# <<<` correspondente), valida com `caddy validate`, faz backup do Caddyfile e recarrega. Os outros sites do Caddy (como o NIA) não são alterados. O HTTPS é emitido e renovado pelo próprio Caddy;
   **nginx:** instala `nginx`/`certbot`, cria o site e emite o certificado com o certbot;
4. testa todas as páginas.

Se o DNS ainda não tiver propagado, o site fica no ar em HTTP e o script avisa. Depois é só rodar o mesmo comando de novo.

### Opções

| Variável | Padrão | Uso |
|---|---|---|
| `AMBIENTE` | `previa` | `producao` publica nos domínios de produção |
| `DOMINIO` | os do ambiente | publicar em outros domínios (separados por espaço) |
| `EMAIL` | (vazio) | e-mail de avisos do Let's Encrypt |
| `BRANCH` | `main` | publicar outro branch do repositório |
| `SEM_SSL` | `0` | `1` pula o certificado HTTPS (só nginx) |
| `CADDYFILE` | detectado | caminho do Caddyfile, se não for o padrão |

Exemplo: `AMBIENTE=producao DOMINIO="updown.com.br www.updown.com.br" EMAIL=comercial@updown.com.br bash /root/instalar-site.sh`

## Atualizar o site

1. Altere os arquivos dentro de `site/` e faça commit/push neste repositório.
2. No console do servidor, publique na prévia e confira em https://site.updown.com.br:

```bash
bash /root/instalar-site.sh
```

3. Aprovado, publique na produção:

```bash
AMBIENTE=producao bash /root/instalar-site.sh
```

Se o próprio `instalar-site.sh` mudou, baixe-o de novo antes (primeiro comando de "Instalar").

O serviço da Central (`updown-central`) é um só para os dois ambientes, com o IXC e a Cielo reais: login e pagamento feitos na prévia são de verdade. Depois que a produção existe, só `AMBIENTE=producao` atualiza esse serviço; mudanças em `central/central_api.py` não passam pela prévia.

A versão anterior fica guardada em `/var/www/site-updown.anterior-AAAAMMDD-HHMMSS` (na produção, `/var/www/updown-producao.anterior-...`; troque o nome nos comandos abaixo).

### Voltar para a versão anterior

```bash
ls -d /var/www/site-updown.anterior-*          # escolha a versão
mv /var/www/site-updown /var/www/site-updown.com-problema
mv /var/www/site-updown.anterior-AAAAMMDD-HHMMSS /var/www/site-updown
```

## Configuração no servidor

| Item | Local |
|---|---|
| Arquivos publicados | `/var/www/site-updown` (prévia) e `/var/www/updown-producao` (produção) |
| Configuração (Caddy) | blocos `# >>> site-updown` e `# >>> updown-producao` em `/etc/caddy/Caddyfile` |
| Backups do Caddyfile | `/etc/caddy/Caddyfile.bkp-AAAAMMDD-HHMMSS` |
| Configuração (nginx) | `/etc/nginx/sites-available/site-updown` e `updown-producao` |

Comandos úteis (Caddy):

```bash
caddy validate --config /etc/caddy/Caddyfile   # validar
systemctl reload caddy                         # recarregar
journalctl -u caddy -n 50 --no-pager           # log (certificado, erros)
```

Para tirar o site do ar no Caddy: apague o bloco do ambiente (de `# >>>` até `# <<<`) no Caddyfile e rode `systemctl reload caddy`.

## Hospedagem Apache (cPanel), se precisar

Envie o conteúdo de `site/` para `public_html`. O `.htaccess` incluído já força HTTPS, serve `/planos` a partir de `planos/index.html` e configura cache e compressão.

## Cabeçalhos de segurança da Central (PCI-DSS v4.0.1)

O `instalar-site.sh` publica HSTS e uma CSP mínima no site todo e, na `/central`
(pagamento com cartão via Silent Order Post da Cielo):

- **bloqueando já**: `frame-ancestors 'none'` + `X-Frame-Options DENY`, `base-uri`, `object-src`;
- **Report-Only**: a lista completa de scripts autorizados (req. 6.4.3). Qualquer script fora
  da lista gera um registro no journal (req. 11.6.1):
  `journalctl -u updown-central | grep csp:`

Depois de alguns dias sem violações inesperadas (teste também um pagamento no sandbox),
passe a bloquear rodando o instalador com `CSP_FORCAR=1`.

Mudou um `<script>` inline de `site/central/index.html`? Recalcule os hashes e troque em
`CSP_CENTRAL_RO` no instalador:

```bash
python3 -c "import re,hashlib,base64;h=open('site/central/index.html').read();[print(\"'sha256-%s'\" % base64.b64encode(hashlib.sha256(m.encode()).digest()).decode()) for m in re.findall(r'<script(?![^>]*\\bsrc=)[^>]*>(.*?)</script>',h,re.S)]"
```

## Serviços externos usados pelo site

Continuam vindo de fora e não fazem parte deste repositório:

- Chat **Opa! Suite** — `opasuite.updown.com.br`
- **IXC** — `ixc.updown.com.br` (só o serviço `central/central_api.py` fala com ele; os links "Central do Cliente", "2ª Via de Boleto" e "Área do cliente" levam para `/central`)
- **VLibras** (acessibilidade em Libras)
- **Google Fonts** (Inter), **Google Tag Manager / Analytics** e **Meta Pixel**

## Observações

- O Caddyfile pode ter `CADDYFILE=/caminho/do/arquivo` informado na execução, se não for o padrão.
- 24 logos de canais em `.png` (pasta `site/images/grade` e `site/images/canais`) davam erro 404 no site de origem. Eles foram gerados a partir das versões `.webp` que já existiam. Além disso, o nginx entrega o `.webp` caso algum `.png` dessas pastas não exista.
- `site/central/index.html` foi feita a partir de `site/contato/index.html` (mesmo cabeçalho/rodapé Astro); o conteúdo vem de `assets/updown-central.js`. Os links para `/central` também foram trocados em `_astro/Header.*.js` e `_astro/Footer.*.js`.
- O código-fonte em Astro não está aqui: este repositório guarda o site já gerado. Mudanças de layout feitas no projeto Astro precisam ser geradas de novo (`npm run build`) e o conteúdo de `dist/` copiado para `site/`.
