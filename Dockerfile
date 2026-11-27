# Start from an official image that already has Node.js installed (small "alpine" Linux variant)
FROM node:22-alpine

# All following commands run inside /app in the image
WORKDIR /app

# Copy only the dependency list first, so Docker can reuse the installed packages
# when you change code but not dependencies (faster rebuilds)
COPY package.json package-lock.json ./
RUN npm ci --omit=dev

# Copy the backend source code (the frontend is deployed separately to S3)
COPY backend ./backend

ENV NODE_ENV=production
EXPOSE 5000

CMD ["node", "backend/server.js"]
