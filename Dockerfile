# Hum-Dard all-in-one server: PostgreSQL 17 + PostgREST + Node gateway (auth, storage, realtime, scheduler)
# + the Flutter web app, all on ONE port ($PORT, default 8000). Persistent data (database, uploads, generated
# secrets) lives in /data — mount a volume there.
#
#   docker build -t humdard . && docker run -p 8000:8000 -v humdard-data:/data -e PUBLIC_URL=https://your.domain humdard
#
# Ops password is generated on first boot:  cat /data/admin-password.txt   (or set ADMIN_PASSWORD)

FROM debian:bookworm-slim AS postgrest
RUN apt-get update && apt-get install -y --no-install-recommends curl ca-certificates xz-utils \
 && curl -fsSL https://github.com/PostgREST/postgrest/releases/download/v12.2.12/postgrest-v12.2.12-linux-static-x86-64.tar.xz \
    | tar -xJ -C /usr/local/bin \
 && /usr/local/bin/postgrest --version

FROM node:22-bookworm-slim AS deps
WORKDIR /app/local
COPY local/package.json local/package-lock.json ./
RUN npm ci --omit=dev

FROM postgres:17-bookworm
COPY --from=node:22-bookworm-slim /usr/local/bin/node /usr/local/bin/node
COPY --from=postgrest /usr/local/bin/postgrest /usr/local/bin/postgrest
WORKDIR /app
COPY supabase/migrations supabase/migrations
COPY supabase/seed.sql supabase/seed.sql
COPY local/*.mjs local/package.json local/
COPY local/sql local/sql
COPY --from=deps /app/local/node_modules local/node_modules
COPY deploy/web deploy/web
COPY deploy/download deploy/download

ENV PORT=8000 \
    HUMDARD_DATA_DIR=/data \
    PG_BIN=/usr/lib/postgresql/17/bin \
    POSTGREST_BIN=/usr/local/bin/postgrest \
    WEB_ROOT=/app/deploy/web \
    NODE_ENV=production
EXPOSE 8000
VOLUME ["/data"]
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s CMD node -e "fetch('http://127.0.0.1:'+process.env.PORT+'/healthz').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"
ENTRYPOINT []
CMD ["node", "local/hum.mjs", "start"]
