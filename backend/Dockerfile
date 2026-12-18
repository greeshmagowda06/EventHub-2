FROM node:22-alpine

WORKDIR /app

COPY --chown=node:node package*.json ./
RUN apk upgrade --no-cache \
    && npm ci --omit=dev \
    && npm cache clean --force \
    && rm -rf /usr/local/lib/node_modules/npm /usr/local/bin/npm /usr/local/bin/npx

COPY --chown=node:node . .

ENV NODE_ENV=production
ENV HOST=0.0.0.0

USER node

EXPOSE 5000

CMD ["node", "server.js"]