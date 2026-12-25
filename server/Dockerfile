FROM node:22-alpine
ENV NODE_ENV=development
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev
COPY . .
RUN mkdir -p /data/media && chown node:node /data/media
USER node
EXPOSE 8080
CMD ["node", "server.js"]
