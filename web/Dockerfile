# Build the Angular app, then serve it with nginx (which also proxies /api and /ws to the backend).
# Also serves the Flutter web app at /app: run deploy/build-web-app.sh first (it fills web/app-dist).
FROM node:22-alpine AS build
WORKDIR /src
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
RUN npx ng build --configuration production

FROM nginx:1.27-alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY security-headers.conf /etc/nginx/snippets/security-headers.conf
COPY --from=build /src/dist/web/browser /usr/share/nginx/html
# the phone app built for browsers (deploy/build-web-app.sh), at /app
COPY app-dist /usr/share/nginx/html/app
COPY security-headers-app.conf /etc/nginx/snippets/security-headers-app.conf
EXPOSE 80
HEALTHCHECK CMD wget -qO- http://127.0.0.1/healthz || exit 1
