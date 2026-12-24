# syntax=docker/dockerfile:1

FROM node:22-bookworm-slim

WORKDIR /app

ENV NEXT_TELEMETRY_DISABLED=1

COPY package.json package-lock.json ./
RUN npm ci

COPY . .

ARG NEXT_PUBLIC_API_URL=http://127.0.0.1:3041
ENV NEXT_PUBLIC_API_URL=$NEXT_PUBLIC_API_URL

# O Next grava o destino do /api no build, então o endereço da API precisa chegar aqui.
ARG API_PROXY_URL=http://api:3041
ENV API_PROXY_URL=$API_PROXY_URL

RUN npm run build

EXPOSE 3042

CMD ["npx", "next", "start", "-p", "3042", "-H", "0.0.0.0"]
