# syntax=docker/dockerfile:1
# The current app (v3 has its own: v3/Dockerfile). CI builds and publishes it:
# .github/workflows/image.yml. How it runs on the servers: https://github.com/babajka/deploy.
# Needs the lib and assets submodules checked out. To build it locally:
#   docker build --build-arg WIR_ENV=staging --build-arg BACKEND_URL=https://api.wir.by \
#     --secret id=google_key,env=BABAJKA_GOOGLE_API_KEY -t babajka-frontend .
FROM node:18-bookworm-slim AS build
WORKDIR /app
COPY package.json package-lock.json ./
# postinstall downloads translations; that is the separate step below.
RUN npm ci --ignore-scripts
COPY . .
RUN --mount=type=secret,id=google_key,required=true \
  export BABAJKA_GOOGLE_API_KEY="$(cat /run/secrets/google_key)" \
  && node bin/fetchDict.js && node bin/fetchTeam.js
# `next build` uses these two settings, and changing them when the container starts doesn't redo it:
# - WIR_ENV (staging or production) is compiled into the pages, e.g. staging pages get `noindex`.
#   That's why staging and production each need their own image.
# - BACKEND_URL is the API that `next build` calls to generate the home page and the game pages.
#   If that API is down, the build fails.
ARG WIR_ENV
ARG BACKEND_URL
RUN test "$WIR_ENV" = staging || test "$WIR_ENV" = production
RUN test -n "$BACKEND_URL"
RUN WIR_ENV=$WIR_ENV BACKEND_URL=$BACKEND_URL NODE_ENV=production NODE_OPTIONS=--openssl-legacy-provider npx next build
RUN npm prune --omit=dev --ignore-scripts && rm -rf .next/cache
# Next refreshes the prerendered pages on disk while running, under whatever user compose sets.
RUN chmod -R a+rwX .next

FROM node:18-bookworm-slim
WORKDIR /app
ARG WIR_ENV
ENV NODE_ENV=production WIR_ENV=$WIR_ENV PORT=3000
COPY --from=build /app ./
USER node
EXPOSE 3000
CMD ["node", "server.js", "--port=3000"]
