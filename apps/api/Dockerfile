FROM node:20-alpine AS build
WORKDIR /repo
COPY package.json tsconfig.base.json ./
COPY packages/shared ./packages/shared
COPY apps/api ./apps/api
RUN npm install --no-package-lock
RUN npm -w @iccp/api run build

FROM node:20-alpine AS runtime
WORKDIR /app
ENV NODE_ENV=production
COPY package.json ./
COPY packages/shared/package.json ./packages/shared/
COPY apps/api/package.json ./apps/api/
RUN npm install --no-package-lock --omit=dev --ignore-scripts
COPY --from=build /repo/apps/api/dist ./dist
COPY apps/api/sql ./sql
COPY apps/api/src/data ./data
EXPOSE 3001
CMD ["node", "dist/server.js"]
