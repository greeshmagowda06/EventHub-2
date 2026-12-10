FROM node:22-alpine

WORKDIR /app

COPY --chown=node:node package*.json ./
RUN npm ci --omit=dev

COPY --chown=node:node . .

ENV NODE_ENV=production
ENV HOST=0.0.0.0

USER node

EXPOSE 5000

CMD ["npm", "start"]