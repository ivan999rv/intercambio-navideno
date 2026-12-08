FROM node:22-slim
WORKDIR /srv
COPY policy.cjs server.cjs ./
USER node
CMD ["node", "server.cjs"]
