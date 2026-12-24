# MarcaInk na Railway

Um projeto com quatro serviços, todos puxando a `main`:

| Serviço | Pasta raiz | Arquivo de configuração | Endereço público |
|---|---|---|---|
| `Postgres` | — | banco da própria Railway | não |
| `api` | `/api` | `/api/railway.json` | **não** (só rede interna, porta 3041) |
| `lembretes` | `/api` | `/api/railway.lembretes.json` | não (roda de hora em hora) |
| `web` | `/web` | `/web/railway.json` | sim, porta 3042 |

## Variáveis

`api` e `lembretes`:

| Variável | Valor |
|---|---|
| `DATABASE_URL` | `${{Postgres.DATABASE_URL}}` |
| `SECRET_KEY_BASE` | segredo novo (`openssl rand -hex 64`), igual nos dois |
| `JWT_SECRET` | outro segredo novo, igual nos dois |
| `WEB_ORIGIN` | `https://` + domínio do `web` |
| `CORS_ORIGINS` | o mesmo do `WEB_ORIGIN` |
| `TRUST_REAL_IP` | `1` |
| `PORT` | `3041` (só na `api`; sem isso a checagem de saúde da Railway falha) |
| `ACESSO_LIBERADO` | `1` durante o piloto |

`web` (precisam existir **antes** do build):

| Variável | Valor |
|---|---|
| `NEXT_PUBLIC_API_URL` | `same-origin` |
| `PORT` | `3042` |
| `API_PROXY_URL` | `http://api.railway.internal:3041` |

Não use `ALLOW_PASSWORD_RESET_PREVIEW`: em produção ele é ignorado de propósito.

## Piloto sem cobrança e sem e-mail

- Com `ACESSO_LIBERADO=1` e sem chave do AbacatePay, nenhum estúdio paga, o teste não vence e não há limite de equipe. Vale para **qualquer** conta criada no site.
- O painel não mostra nada sobre isso: a tela "Plano" some do menu e volta quando a cobrança for ligada.
- Se alguém esquecer a senha, gere o link no serviço `api` e mande para a pessoa (vale 30 minutos):
  `bin/rails 'accounts:reset_link[email@exemplo.com]'`

## Ligar a cobrança depois

1. Preencha `ABACATEPAY_API_KEY` e `ABACATEPAY_WEBHOOK_SECRET` e apague `ACESSO_LIBERADO`, em `api` e `lembretes`.
2. O webhook aponta para `/webhooks/abacate`, na API. Como ela não tem endereço público e o site só encaminha `/api`, esse caminho precisa ser liberado antes.
3. Quem já passou dos 14 dias de teste cai na tela de planos e o link pausa até assinar. Avise antes.

## Backup

O serviço `backup` (pasta raiz `/backup`, sem endereço público) roda todo dia às 3h17 de Brasília. Ele copia o banco, protege com senha, envia para o bucket `backups`, baixa de volta e restaura num banco temporário para conferir. Guarda 30 dias. Se algo falhar, a execução fica vermelha na Railway.

| Variável | Valor |
|---|---|
| `DATABASE_URL` | `${{Postgres.DATABASE_URL}}` |
| `BACKUP_PASSWORD` | senha das cópias. **Guarde também fora da Railway**: sem ela, nenhuma cópia abre |
| `S3_BUCKET`, `S3_ENDPOINT`, `S3_REGION`, `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY` | referências ao bucket `backups` |

Se trocar a senha, as cópias antigas continuam abrindo só com a senha antiga.

Para restaurar, baixe o arquivo do bucket e aponte para um banco **vazio** primeiro:
`BACKUP_PASSWORD=... backup/restaurar.sh arquivo.dump.gpg URL_DO_BANCO`

## E-mail

A Railway só libera SMTP no plano Pro. Nos planos menores é preciso um serviço de e-mail com API HTTPS (Resend, por exemplo), o que pede um ajuste no código.
