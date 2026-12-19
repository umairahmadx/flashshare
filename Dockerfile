# syntax=docker/dockerfile:1

FROM ghcr.io/cirruslabs/flutter:stable AS build
WORKDIR /app
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get
COPY . .
RUN flutter build web --release --no-wasm-dry-run --pwa-strategy=none && rm -f build/web/flutter_service_worker.js

FROM node:22-alpine
WORKDIR /app
ENV PORT=8080
COPY --from=build /app/build/web ./build/web
COPY server/server.mjs ./server/server.mjs
EXPOSE 8080
CMD ["node", "server/server.mjs"]
