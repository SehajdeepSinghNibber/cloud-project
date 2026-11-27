# Deployment Notes: MERN E-commerce on AWS

This file explains what was changed in the project and how it was deployed to AWS. Everything runs on the **AWS Free account plan**: no paid upgrades, no domains bought, and Stripe and Cloudinary stay in free test mode.

**Live site:** https://d7ec05s2lu49p.cloudfront.net

---

## 1. Architecture

```
                    Browser (HTTPS)
                          │
                          ▼
          ┌───────────────────────────────┐
          │  CloudFront  (d7ec05s2lu49p)  │
          └───────────────────────────────┘
             │ default (*)          │ /api/*
             ▼                      ▼
   ┌───────────────────┐   ┌──────────────────────────────┐
   │ S3 bucket         │   │ EC2 t4g.micro  (port 5000)   │
   │ React build       │   │ Docker Compose:              │
   │ (private, via OAC)│   │  ├─ backend  (Node/Express)  │
   └───────────────────┘   │  └─ mongo:7  (internal only) │
                           └──────────────────────────────┘
```

- **Frontend** (React/Vite): built to static files and served from S3 through CloudFront.
- **Backend** (Express API): runs in a Docker container on one EC2 instance.
- **Database**: MongoDB 7 runs in a second container on the same instance, so no Atlas account is needed.
- The site and the API share one CloudFront domain. The browser only ever calls `/api/...` on the same origin, which means no CORS setup is needed and the auth cookies work.

---

## 2. Code changes

### Removed Redis (Upstash)
Redis was only used for two things, and both were moved or dropped so there is one fewer external service to run:

| Where | Before | After |
|---|---|---|
| `backend/controllers/auth.controller.js` | Refresh tokens stored in Redis under `refresh_token:<userId>` with a 7-day TTL | Stored on the user document in MongoDB. The JWT still expires after 7 days. Logout `$unset`s it. |
| `backend/models/user.model.js` | — | New `refreshToken` field with `select: false`, so it never appears in normal queries |
| `backend/controllers/product.controller.js` | Featured products cached in Redis | Read straight from MongoDB with `.lean()`. The cache-refresh helper was removed. |
| `backend/lib/redis.js` | Redis client | **Deleted** |
| `package.json` | `ioredis` dependency | **Removed**. Lockfiles were regenerated. |

`UPSTASH_REDIS_URL` is no longer needed.

### New files
- **`Dockerfile`**: `node:22-alpine`. Installs production dependencies only (`npm ci --omit=dev`), copies `backend/`, and runs `node backend/server.js` on port 5000. The frontend is not included because it is served from S3.
- **`docker-compose.yml`**: two services:
  - `backend`: built from the Dockerfile. It reads secrets from `.env` at runtime, so they are never baked into the image. `MONGO_URI` points to `mongodb://mongo:27017/mern-ecommerce`.
  - `mongo`: `mongo:7` with `--wiredTigerCacheSizeGB 0.25` so it fits in 1 GB of RAM. It has **no published port** and is reachable only by the backend. Data lives in the named volume `mongo-data`.
  - Both use `restart: unless-stopped`, so they come back after a reboot.
- **`.dockerignore`**: keeps `node_modules`, `frontend`, `.git`, `.env*` and logs out of the image.
- **`.env.example`**: a template listing every variable the app needs (`PORT`, `NODE_ENV`, `MONGO_URI`, JWT secrets, Cloudinary, Stripe, `CLIENT_URL`).

No frontend source changes were needed. `frontend/src/lib/axios.js` already uses `/api` in production.

> Note: `LICENSE` also shows as deleted in the working tree. This is separate from the deployment, so restore it with `git checkout -- LICENSE` if the deletion was not intended.

---

## 3. AWS resources (region `ap-southeast-2`, Sydney)

| Resource | Name / ID | Details |
|---|---|---|
| EC2 instance | `mern-backend` · `i-07dc6386894a16015` | `t4g.micro` (ARM, 1 GB RAM), Amazon Linux 2023 arm64, key pair `mern-ec2`, public DNS `ec2-3-27-231-228.ap-southeast-2.compute.amazonaws.com` |
| Security group | `mern-backend-sg` | **22/tcp** open only to the owner's IP (`/32`). **5000/tcp** open only to the CloudFront origin-facing prefix list (`pl-b8a742d1`), so the API cannot be reached directly from the internet. MongoDB is not exposed at all. |
| S3 bucket | `mern-ecommerce-frontend-080426581226` | Holds the Vite `dist/` build. The bucket stays **private** and only CloudFront can read it, through Origin Access Control `E2P8G16KSDUI4X`. |
| CloudFront distribution | `ES15633D7FAEE` → `d7ec05s2lu49p.cloudfront.net` | Price class 200. Two origins and two behaviours (below). |
| CloudFront Function | `mern-spa-rewrite` | Runs on viewer requests for the S3 behaviour. It rewrites paths without a file extension (such as `/login`) to `/index.html`, so React Router deep links work. |

**CloudFront behaviours**

| Path | Origin | Cache policy | Notes |
|---|---|---|---|
| `/api/*` | `ec2-backend` (HTTP, port 5000) | CachingDisabled | Origin request policy AllViewerExceptHostHeader forwards cookies, query strings and headers. All HTTP methods are allowed. HTTPS only. |
| `*` (default) | `s3-frontend` | CachingOptimized | Redirects HTTP to HTTPS. The SPA rewrite function is attached. |

HTTPS comes from CloudFront's default `*.cloudfront.net` certificate, so no domain or ACM certificate was needed.

---

## 4. How it was deployed (step by step)

1. **Checked the account plan** before creating anything:
   ```bash
   aws freetier get-account-plan-state   # → accountPlanType: FREE
   ```
2. **Made the backend container-ready**: removed Redis and added the Dockerfile, compose file, `.dockerignore` and `.env.example` (section 2).
3. **Created the EC2 instance** `mern-backend` (t4g.micro, Amazon Linux 2023 arm64) with key pair `mern-ec2` and security group `mern-backend-sg`.
4. **Installed Docker and the Compose plugin** on the instance, copied the project over, and created a production `.env` on the server from `.env.example`. The `.env` has real JWT secrets, Cloudinary/Stripe test keys, and `CLIENT_URL` set to the CloudFront URL.
5. **Started the stack** on the instance:
   ```bash
   docker compose up -d --build
   ```
6. **Built the frontend** locally and uploaded it to S3:
   ```bash
   cd frontend && npm run build
   aws s3 sync dist/ s3://mern-ecommerce-frontend-080426581226/ --delete
   ```
7. **Created the CloudFront distribution** with the S3 origin (OAC) and the EC2 origin (port 5000), the `/api/*` behaviour, and the `mern-spa-rewrite` function. Added the bucket policy that lets CloudFront read the bucket.
8. **Locked down port 5000** in the security group so it accepts traffic only from the CloudFront prefix list.
9. **Verified** the deployment (all three checks returned `200`):
   ```bash
   curl -I https://d7ec05s2lu49p.cloudfront.net/                       # homepage (S3)
   curl -I https://d7ec05s2lu49p.cloudfront.net/login                  # SPA deep link
   curl    https://d7ec05s2lu49p.cloudfront.net/api/products/featured  # API (EC2 + Mongo)
   ```

---

## 5. Redeploying after changes

**Backend change:** push the new code to the instance, then run:
```bash
ssh -i mern-ec2.pem ec2-user@ec2-3-27-231-228.ap-southeast-2.compute.amazonaws.com
cd mern-ecommerce        # project directory on the instance
docker compose up -d --build
docker compose logs -f backend
```
If your home IP has changed, update the port 22 rule in `mern-backend-sg` first.

**Frontend change:**
```bash
cd frontend && npm run build
aws s3 sync dist/ s3://mern-ecommerce-frontend-080426581226/ --delete
aws cloudfront create-invalidation --distribution-id ES15633D7FAEE --paths "/*"
```

**Make yourself admin** (the app has no admin sign-up):
```bash
docker compose exec mongo mongosh mern-ecommerce \
  --eval 'db.users.updateOne({email:"you@example.com"},{$set:{role:"admin"}})'
```

---

## 6. Cost and cleanup

- The account is on the **Free plan** with $100 in credits, valid until **2027-05-26**. A Free-plan account cannot be charged. When the credits or the time run out, AWS closes the account instead of billing it, unless you upgrade.
- **Do not** upgrade to a paid plan, buy a domain, or turn on paid add-ons.
- Stop the EC2 instance when you are not demoing to save credits. A stopped instance only uses credits for its EBS storage. After a restart, the CloudFront origin must be updated if the public DNS changes.

**Full teardown** (in this order):
1. Disable, then delete the CloudFront distribution `ES15633D7FAEE`. Delete the `mern-spa-rewrite` function and the OAC.
2. Empty and delete the S3 bucket `mern-ecommerce-frontend-080426581226`.
3. Terminate `i-07dc6386894a16015`, then delete `mern-backend-sg` and the `mern-ec2` key pair.
