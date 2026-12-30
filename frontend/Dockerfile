# Stage 1: build the Angular app (Angular 22 needs Node 22.22+ or 24.15+, not Node 18)
FROM node:24-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build

# Stage 2: serve the static files
FROM nginx:alpine
# Host and port of the backend, replaced in the template when the container starts
ENV BACKEND_URL=backend:8080
COPY nginx.conf.template /etc/nginx/templates/default.conf.template
COPY --from=build /app/dist/frontend/browser /usr/share/nginx/html
EXPOSE 80
