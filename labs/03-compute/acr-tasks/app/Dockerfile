FROM node:22-alpine AS build

WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund

COPY index.html vite.config.js ./
COPY src/ ./src/

ARG LAB_EDITION=build-one
ARG LAB_THEME=violet
ENV VITE_LAB_EDITION=$LAB_EDITION VITE_LAB_THEME=$LAB_THEME
RUN npm run build

FROM nginxinc/nginx-unprivileged:stable-alpine AS runtime

COPY default.conf /etc/nginx/conf.d/default.conf
COPY --from=build /app/dist/ /usr/share/nginx/html/

USER 101
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD wget -q -O /dev/null http://127.0.0.1:8080/healthz || exit 1
