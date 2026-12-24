# MarcaInk

SaaS de agendamento para estúdios de tatuagem — painel do dono, fluxo público do cliente e assinatura com **AbacatePay**.

## Stack

| Parte | Tecnologia |
|-------|------------|
| API | Ruby 3.3 · Ruby on Rails 8.1 (API-only), PostgreSQL |
| Web | Next.js 16, React 19, Tailwind CSS 4, TypeScript |

## Rodar localmente

### 1. Banco

```bash
# PostgreSQL com usuário marcaink / marcaink (ou ajuste api/config/database.yml)
createdb marcaink_development -O marcaink
```

### 2. API (porta 3041)

```bash
cd api
bundle config set --local path 'vendor/bundle'
bundle install
bin/rails db:migrate db:seed
bin/rails server -p 3041 -b 127.0.0.1
```

### 3. Frontend (porta 3042)

```bash
cd web
npm install
npm run dev
```

Abra [http://127.0.0.1:3042](http://127.0.0.1:3042).

### Testes e checagens

```bash
cd api
bin/rails db:create RAILS_ENV=test
bin/rails test          # testes de request: agendamento, permissões, pagamentos, senha
bin/rubocop && bin/brakeman

cd ../web
npm run lint && npx tsc --noEmit && npm run build
```

O CI em `.github/workflows/ci.yml` roda tudo isso a cada push e pull request.

### Docker

Sobe Postgres, API e frontend juntos. Senha, segredo e portas ficam no `.env`.

```bash
copy .env.example .env
docker compose up --build
```

No PowerShell, `copy .env.example .env`. No terminal Unix, `cp .env.example .env`. Troque `POSTGRES_PASSWORD` e `JWT_SECRET` antes de subir. A porta do banco no computador vem de `DB_PORT` (5433 por padrão, para não bater com um Postgres local na 5432).

O site fica em [http://127.0.0.1:3042](http://127.0.0.1:3042) e a API em [http://127.0.0.1:3041](http://127.0.0.1:3041).

**Conta demo:** `demo@marcaink.app` / `demo12345`  
**Agenda pública:** `/s/black-needle`

Para subir na Railway, veja [docs/railway.md](docs/railway.md).

## E-mail

Com `SMTP_ADDRESS` preenchido, a API manda o link de "esqueci minha senha" e a confirmação de agendamento para o cliente, com o link de cancelamento (`/cancelar/<token>`). Sem SMTP, nenhum e-mail sai; a tela de confirmação mostra o link de cancelamento.

`ALLOW_PASSWORD_RESET_PREVIEW=1` mostra o link de redefinição na própria tela quando não há SMTP. Serve só para testar na sua máquina: com isso ligado, quem souber o e-mail troca a senha da conta. Vem desligado e é ignorado em produção.

## Lembrete do horário

Um dia antes da sessão, o cliente recebe um lembrete com o link de cancelamento. O lembrete sai por e-mail quando o SMTP está configurado e pelo WhatsApp quando a API oficial está configurada. Cada sessão recebe no máximo um lembrete, e quem marcou com menos de 3 horas de antecedência não recebe.

- **Rodar:** `bin/rails reminders:send` manda os lembretes que estão na hora. No Docker Compose, o serviço `reminders` roda isso a cada 15 minutos. Num servidor sem Docker, agende o mesmo comando no cron a cada 15 minutos.
- **WhatsApp:** usa a WhatsApp Cloud API, da Meta. Preencha `WHATSAPP_TOKEN`, `WHATSAPP_PHONE_NUMBER_ID` e `WHATSAPP_REMINDER_TEMPLATE` no `.env`. O modelo precisa estar aprovado na Meta, em português (`pt_BR`), com 5 variáveis no corpo: `{{1}}` nome do cliente, `{{2}}` nome do lugar, `{{3}}` serviço, `{{4}}` dia e `{{5}}` hora. Exemplo de texto: "Oi, {{1}}! Lembrete do seu horário no {{2}}: {{3}}, dia {{4}} às {{5}}. Se não puder vir, responda esta mensagem."
- **Sem a API:** no detalhe da sessão, na agenda, o botão "Lembrar no WhatsApp" abre o WhatsApp do celular ou do computador com a mensagem pronta para o cliente.

## Quando o plano vence

O dono nunca perde os dados: agenda, clientes e caixa continuam abertos. O que pausa é o link de agendamento.

- **Teste grátis:** o dono recebe e-mail 3 dias e 1 dia antes do fim, e outro quando o link pausa. O painel mostra uma faixa nos últimos 3 dias.
- **Cobrança que falhou:** o link continua no ar por 7 dias de tolerância. O dono recebe e-mail na hora, outro 2 dias antes de o link pausar e outro quando pausa. O painel mostra até quando o link fica no ar.
- **Plano cancelado:** o acesso vai até o fim do período pago, com e-mail 3 dias antes.
- **Renovação que não chegou:** se o aviso da AbacatePay se perder, o plano ativo ainda vale 5 dias depois do fim do período.
- **Rodar:** `bin/rails billing:notify` manda os avisos que estão na hora (cada um sai uma vez). No Docker Compose, o serviço `reminders` roda junto com os lembretes, a cada 15 minutos. Os e-mails precisam do SMTP configurado.

## Segurança

- Login, cadastro, redefinição de senha, horários públicos, agendamento e cancelamento têm limite de tentativas por IP.
- Trocar a senha ou desativar alguém derruba as sessões abertas dessa pessoa.

## AbacatePay (assinaturas)

Fluxo: o dono escolhe o plano → a API cria (ou reaproveita) o produto do plano e o cliente no AbacatePay e abre uma **cobrança de assinatura mensal** → o dono paga no checkout → o webhook `subscription.completed` chega assinado → só aí o plano muda.

| Rota | O que faz |
| --- | --- |
| `GET /api/v1/billing` | situação da assinatura |
| `POST /api/v1/billing/checkout` `{ plan }` | abre o checkout (só o dono) |
| `POST /api/v1/billing/cancel` | cancela; o acesso segue até o fim do período pago |
| `POST /webhooks/abacate` | eventos do AbacatePay |

Eventos tratados: `subscription.completed` (ativa e aplica o plano), `subscription.renewed` (renova), `subscription.payment_failed` (em atraso), `subscription.cancelled` (cancela). Ao trocar de plano, a assinatura antiga é cancelada depois que a nova é paga.

Segurança do webhook: exige o `webhookSecret` da URL **e** a assinatura `X-Webhook-Signature` (HMAC-SHA256 do corpo), ou o formato Standard Webhooks (`webhook-id`, `webhook-timestamp`, `webhook-signature`). Sem isso, responde 401. Eventos repetidos são ignorados.

Sem `ABACATEPAY_API_KEY`, o billing fica em **modo demonstração** (ativa na hora, sem cobrar) — só fora de produção.

### Testar no sandbox (localhost)

O AbacatePay só envia webhook para HTTPS, então em localhost use a CLI deles no lugar de cadastrar webhook no painel:

```bash
# .env da API
ABACATEPAY_API_KEY=abc_dev_...          # chave do modo Dev
ABACATEPAY_WEBHOOK_SECRET=um-segredo-qualquer

npm i -g @abacatepay/cli
abacatepay login
abacatepay listen --forward-to "http://localhost:3000/webhooks/abacate?webhookSecret=um-segredo-qualquer"
```

Depois, no app: **Plano → Assinar** → pague com cartão de teste no checkout → o terminal da CLI mostra o `subscription.completed` e o plano muda. Para disparar eventos sem pagar: `abacatepay trigger subscription.renewed`.

Em produção, cadastre no painel o webhook `https://SEU_DOMINIO/webhooks/abacate?webhookSecret=SEU_SECRET` com os eventos de assinatura.

## Licença

MIT