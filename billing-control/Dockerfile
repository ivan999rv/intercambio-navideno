FROM node:22-slim
WORKDIR /srv
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --no-audit --no-fund
COPY policy.cjs server.cjs ./
USER node
CMD ["node", "server.cjs"]
