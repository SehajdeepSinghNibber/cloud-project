# MERN E-commerce Store: Complete Project Guide (A to Z)

This guide covers the whole project: what it does, the technology, the folder layout, the database, every API endpoint, the frontend pages and state, the main user flows, configuration, how to run it locally, and how it's deployed.

> For deployment details only, see [`DEPLOYMENT.md`](DEPLOYMENT.md).

**Live site:** https://d7ec05s2lu49p.cloudfront.net

---

## Table of contents
1. [What the app does](#1-what-the-app-does)
2. [Tech stack](#2-tech-stack)
3. [Folder structure](#3-folder-structure)
4. [Architecture](#4-architecture)
5. [Database models](#5-database-models)
6. [Authentication](#6-authentication)
7. [API reference](#7-api-reference)
8. [Frontend](#8-frontend)
9. [Key flows](#9-key-flows)
10. [Environment variables](#10-environment-variables)
11. [Running locally](#11-running-locally)
12. [Docker](#12-docker)
13. [Deployment on AWS](#13-deployment-on-aws)
14. [Changes made to the original project](#14-changes-made-to-the-original-project)
15. [Known limitations and ideas](#15-known-limitations-and-ideas)
16. [Glossary](#16-glossary)

---

## 1. What the app does

This is an online clothing store with two kinds of users.

**Customers can:**
- Sign up, log in and log out. Sessions use secure cookies.
- Browse 7 categories: jeans, t-shirts, shoes, glasses, jackets, suits and bags.
- See **featured products** in a carousel on the home page.
- Add products to a **cart** that is saved on the server, change quantities, and remove items.
- See "People also bought" recommendations (4 random products).
- Pay with **Stripe Checkout** (test mode).
- Get a **10% gift coupon**, valid for 30 days, after any order of **$200 or more**, and use it on the next purchase.

**Admins** use `/secret-dashboard`, which has three tabs:
- **Create Product**: name, description, price, category and image. The image is uploaded to Cloudinary.
- **Products**: list all products, mark or unmark them as featured, and delete them.
- **Analytics**: total users, products, sales and revenue, plus a 7-day chart of sales and revenue.

---

## 2. Tech stack

| Layer | Technology |
|---|---|
| Frontend | React 18, Vite 5, React Router 6, Tailwind CSS 3, Zustand (state), Axios, Framer Motion (animation), Recharts (charts), lucide-react (icons), react-hot-toast (notifications), react-confetti |
| Backend | Node.js 22, Express 4 (ES modules) |
| Database | MongoDB 7 with Mongoose 8 |
| Auth | JSON Web Tokens (`jsonwebtoken`) in httpOnly cookies, bcryptjs password hashing |
| Payments | Stripe Checkout (`stripe` on the server, `@stripe/stripe-js` in the browser) |
| Images | Cloudinary |
| DevOps | Docker, Docker Compose, AWS (EC2, S3, CloudFront) |

---

## 3. Folder structure

```
mern-ecommerce/
├── backend/
│   ├── server.js                 # Express app entry: middleware, routes, starts server, connects DB
│   ├── controllers/              # Request handlers (the business logic)
│   │   ├── auth.controller.js        signup, login, logout, refreshToken, getProfile
│   │   ├── product.controller.js     CRUD, featured, by category, recommendations
│   │   ├── cart.controller.js        get / add / remove / update quantity
│   │   ├── coupon.controller.js      get my coupon, validate coupon
│   │   ├── payment.controller.js     Stripe checkout session + success handler, gift coupons
│   │   └── analytics.controller.js   totals + daily sales aggregation
│   ├── routes/                   # URL → controller mapping (one file per resource)
│   ├── middleware/
│   │   └── auth.middleware.js        protectRoute (logged in), adminRoute (role = admin)
│   ├── models/                   # Mongoose schemas: User, Product, Order, Coupon
│   └── lib/
│       ├── db.js                     MongoDB connection
│       ├── cloudinary.js             Cloudinary client
│       └── stripe.js                 Stripe client
├── frontend/
│   ├── index.html
│   ├── vite.config.js            # dev proxy: /api → http://localhost:5000
│   ├── tailwind.config.js, postcss.config.js, eslint.config.js
│   ├── public/                   # category images + screenshot
│   └── src/
│       ├── main.jsx              # React root + BrowserRouter
│       ├── App.jsx               # routes, auth check, background
│       ├── lib/axios.js          # axios instance (baseURL /api, withCredentials)
│       ├── stores/               # Zustand stores: user, product, cart
│       ├── pages/                # one component per route
│       └── components/           # reusable UI pieces
├── Dockerfile                    # backend image
├── docker-compose.yml            # backend + MongoDB
├── .dockerignore
├── .env.example                  # template for .env (real .env is git-ignored)
├── package.json                  # backend dependencies + scripts
├── README.md
├── DEPLOYMENT.md                 # how it was deployed
└── PROJECT_GUIDE.md              # this file
```

---

## 4. Architecture

```
 Browser ──HTTPS──► CloudFront ──┬── /*      ──► S3 (React build)
                                 └── /api/*  ──► EC2 :5000 ──► Express ──► MongoDB (Docker)
                                                              ├──► Stripe API
                                                              └──► Cloudinary API
```

- The frontend is a single-page app. It calls the backend at `/api/...` on the **same domain**, which avoids CORS problems and lets the cookies work.
- During local development, Vite's proxy forwards `/api` to `localhost:5000`.
- The backend is stateless apart from MongoDB. Sessions live in cookies plus the stored refresh token.
- Request path: **route → middleware (`protectRoute`, `adminRoute`) → controller → Mongoose model**.

---

## 5. Database models

### User (`users`)
| Field | Type | Notes |
|---|---|---|
| `name` | String | required |
| `email` | String | required, unique, lowercased, trimmed |
| `password` | String | required, min 6 characters. **bcrypt-hashed** in a `pre("save")` hook with salt rounds = 10 |
| `cartItems` | `[{ quantity, product → Product }]` | the cart is stored on the user |
| `role` | `"customer"` or `"admin"` | default `customer` |
| `refreshToken` | String | `select: false`, so it is hidden from normal queries |
| `createdAt`, `updatedAt` | Date | timestamps |

Method: `comparePassword(plain)` uses `bcrypt.compare`.

### Product (`products`)
`name`, `description`, `price` (≥ 0), `image` (Cloudinary URL), `category`, `isFeatured` (default false), timestamps.

### Order (`orders`)
`user → User`, `products: [{ product → Product, quantity ≥ 1, price ≥ 0 }]`, `totalAmount`, `stripeSessionId` (unique, so the same payment can't create two orders), timestamps.

### Coupon (`coupons`)
`code` (unique, e.g. `GIFTAB12CD`), `discountPercentage` (0–100), `expirationDate`, `isActive`, `userId → User` (**unique**, so each user has at most one coupon), timestamps.

---

## 6. Authentication

**Two tokens, both stored as httpOnly cookies:**

| Cookie | Lifetime | Signed with | Purpose |
|---|---|---|---|
| `accessToken` | 15 min | `ACCESS_TOKEN_SECRET` | sent with every request; checked by `protectRoute` |
| `refreshToken` | 7 days | `REFRESH_TOKEN_SECRET` | used only to get a new access token. A copy is stored on the user document. |

Cookie settings: `httpOnly` (JavaScript can't read them, which protects against XSS), `sameSite: "strict"` (protects against CSRF), and `secure` in production (HTTPS only).

**How it works:**
1. On **signup or login**, the server creates both tokens, saves the refresh token on the user, and sets both cookies.
2. **Protected requests:** `protectRoute` verifies `accessToken`, loads the user without the password, and sets `req.user`.
3. **Expiry:** when a request gets a `401`, the Axios interceptor in `useUserStore.js` calls `POST /api/auth/refresh-token` once. The server checks that the cookie matches the stored token and issues a new access token, then the original request is retried. If refreshing fails, the user is logged out. A shared `refreshPromise` prevents parallel refresh calls.
4. **Logout** removes the stored refresh token and clears both cookies, so a stolen refresh token stops working.
5. **On app load**, `checkAuth()` calls `GET /api/auth/profile` to restore the session.

Admin access is enforced on the server by `adminRoute` (`role === "admin"`) **and** in the UI (the `/secret-dashboard` route redirects non-admins).

---

## 7. API reference

Base path: `/api`. 🔒 = must be logged in. 👑 = admin only.

### Auth: `/api/auth`
| Method | Path | Access | Body | Returns |
|---|---|---|---|---|
| POST | `/signup` | public | `{ name, email, password }` | user `{ _id, name, email, role }` + cookies |
| POST | `/login` | public | `{ email, password }` | user + cookies (`400` if invalid) |
| POST | `/logout` | public | — | clears cookies |
| POST | `/refresh-token` | refresh cookie | — | new `accessToken` cookie |
| GET | `/profile` | 🔒 | — | current user (no password) |

### Products: `/api/products`
| Method | Path | Access | Notes |
|---|---|---|---|
| GET | `/` | 🔒👑 | `{ products: [...] }` (all products) |
| GET | `/featured` | public | array of featured products |
| GET | `/category/:category` | public | `{ products: [...] }` |
| GET | `/recommendations` | public | 4 random products (`$sample`) |
| POST | `/` | 🔒👑 | `{ name, description, price, image (base64), category }`; the image is uploaded to Cloudinary folder `products` |
| PATCH | `/:id` | 🔒👑 | toggles `isFeatured` |
| DELETE | `/:id` | 🔒👑 | deletes the product and its Cloudinary image |

### Cart: `/api/cart` (all 🔒)
| Method | Path | Body | Notes |
|---|---|---|---|
| GET | `/` | — | cart products with `quantity` |
| POST | `/` | `{ productId }` | adds the item, or adds 1 to its quantity |
| DELETE | `/` | `{ productId }` or empty | removes one item, or empties the cart |
| PUT | `/:id` | `{ quantity }` | sets the quantity; `0` removes the item |

### Coupons: `/api/coupons` (all 🔒)
| Method | Path | Body | Notes |
|---|---|---|---|
| GET | `/` | — | the user's active coupon, or `null` |
| POST | `/validate` | `{ code }` | returns `{ code, discountPercentage }`; an expired coupon is deactivated and returns `404` |

### Payments: `/api/payments` (all 🔒)
| Method | Path | Body | Notes |
|---|---|---|---|
| POST | `/create-checkout-session` | `{ products, couponCode }` | creates a Stripe Checkout session and returns `{ id, totalAmount }` |
| POST | `/checkout-success` | `{ sessionId }` | if paid: deactivates the used coupon, creates the Order, and returns `orderId` |

### Analytics: `/api/analytics`
| Method | Path | Access | Returns |
|---|---|---|---|
| GET | `/` | 🔒👑 | `{ analyticsData: { users, products, totalSales, totalRevenue }, dailySalesData: [{ date, sales, revenue }] }` for the last 7 days, with missing days filled with 0 |

---

## 8. Frontend

### Routes (`App.jsx`)
| Path | Page | Guard |
|---|---|---|
| `/` | HomePage: category grid + featured carousel | — |
| `/signup` | SignUpPage | logged-in users are redirected to `/` |
| `/login` | LoginPage | logged-in users are redirected to `/` |
| `/category/:category` | CategoryPage: product grid | — |
| `/cart` | CartPage: items, recommendations, coupon, order summary | login required |
| `/purchase-success` | PurchaseSuccessPage: confirms the order and shows confetti | login required |
| `/purchase-cancel` | PurchaseCancelPage | login required |
| `/secret-dashboard` | AdminPage (tabs: Create / Products / Analytics) | admin only |

### State (Zustand stores in `src/stores/`)
- **`useUserStore`**: `user`, `loading`, `checkingAuth`. Functions: `signup`, `login`, `logout`, `checkAuth`, `refreshToken`. It also sets up the **Axios 401 → refresh → retry** interceptor.
- **`useProductStore`**: `products`, `loading`. Functions: `createProduct`, `fetchAllProducts`, `fetchProductsByCategory`, `fetchFeaturedProducts`, `deleteProduct`, `toggleFeaturedProduct`.
- **`useCartStore`**: `cart`, `coupon`, `isCouponApplied`, `subtotal`, `total`. Functions: `getCartItems`, `addToCart`, `removeFromCart`, `updateQuantity`, `clearCart`, `getMyCoupon`, `applyCoupon`, `removeCoupon`, `calculateTotals`.

### Components (`src/components/`)
| Component | What it does |
|---|---|
| `Navbar` | logo, Home, Cart (with item count), Dashboard (admins), login/signup/logout |
| `CategoryItem` | category tile linking to `/category/<name>` |
| `FeaturedProducts` | responsive carousel of featured products with an add-to-cart button |
| `ProductCard` | product tile. Adding to the cart asks the user to log in if needed. |
| `CartItem` | line item with +/− quantity buttons and a remove button |
| `OrderSummary` | subtotal, savings and total; "Proceed to Checkout" redirects to Stripe |
| `GiftCouponCard` | enter or apply/remove a coupon, and shows the user's available coupon |
| `PeopleAlsoBought` | 4 recommended products |
| `CreateProductForm` | admin form. The image is read as **base64** with `FileReader` and sent in the JSON body (which is why the server allows 10 MB request bodies). |
| `ProductsList` | admin table with featured toggle (star) and delete |
| `AnalyticsTab` | stat cards + Recharts line chart of sales and revenue |
| `LoadingSpinner` | full-screen spinner while auth is being checked |

Styling: Tailwind with a dark theme (`bg-gray-900`), emerald accents, and a radial gradient background. Animations use Framer Motion.

---

## 9. Key flows

### Checkout
1. The customer clicks **Proceed to Checkout** in `OrderSummary`.
2. The frontend sends `POST /api/payments/create-checkout-session` with the cart and an optional coupon code.
3. The backend builds the Stripe line items (prices in **cents**, currency USD). If the coupon is valid, it creates a one-time Stripe coupon for that percentage. It stores the `userId`, `couponCode` and products in the session **metadata**.
4. If the total is **≥ $200** (20000 cents), the backend creates a new 10% gift coupon for the user. This replaces any old coupon.
5. The frontend calls `stripe.redirectToCheckout({ sessionId })`, which opens the hosted Stripe payment page.
6. Stripe redirects to `CLIENT_URL/purchase-success?session_id=...`, or to `/purchase-cancel` if the customer cancels.
7. `PurchaseSuccessPage` sends `POST /api/payments/checkout-success`. The backend confirms `payment_status === "paid"`, deactivates the used coupon, saves the **Order**, and then the cart is cleared.

**Test card:** `4242 4242 4242 4242`, any future expiry date, any CVC.

### Adding a product (admin)
Pick an image, which `FileReader` turns into base64. `POST /api/products` uploads it to Cloudinary, saves the product with the image's `secure_url`, and adds it to the list.

### Making someone an admin
The UI has no way to do this. Update the database directly:
```bash
docker compose exec mongo mongosh mern-ecommerce \
  --eval 'db.users.updateOne({email:"you@example.com"},{$set:{role:"admin"}})'
```

---

## 10. Environment variables

Copy `.env.example` to `.env` in the project root:

| Variable | Example | Used for |
|---|---|---|
| `PORT` | `5000` | Express port |
| `NODE_ENV` | `development` / `production` | secure cookies; serving `frontend/dist` in production |
| `MONGO_URI` | `mongodb://127.0.0.1:27017/mern-ecommerce` | database (Compose overrides this with `mongodb://mongo:27017/...`) |
| `ACCESS_TOKEN_SECRET` | long random string | signs access tokens |
| `REFRESH_TOKEN_SECRET` | another long random string | signs refresh tokens |
| `CLOUDINARY_CLOUD_NAME` / `_API_KEY` / `_API_SECRET` | from the Cloudinary dashboard | image uploads |
| `STRIPE_SECRET_KEY` | `sk_test_...` | payments (test mode) |
| `CLIENT_URL` | `http://localhost:5173` locally, the CloudFront URL in production | Stripe success and cancel redirects |

Generate a secret with: `node -e "console.log(require('crypto').randomBytes(64).toString('hex'))"`

The Stripe **publishable** key (`pk_test_...`) is hard-coded in `frontend/src/components/OrderSummary.jsx`. It must come from the same Stripe account as `STRIPE_SECRET_KEY`.

`UPSTASH_REDIS_URL` is **no longer used** (see section 14).

---

## 11. Running locally

**Prerequisites:** Node.js 20+ and MongoDB, either installed locally or started with Docker: `docker run -d -p 27017:27017 mongo:7`.

```bash
# 1. install dependencies
npm install
npm install --prefix frontend

# 2. configure
cp .env.example .env        # then fill in the values

# 3. start the backend (auto-restarts on changes) → http://localhost:5000
npm run dev

# 4. in a second terminal, start the frontend → http://localhost:5173
npm run dev --prefix frontend
```

### Scripts
| Where | Script | Does |
|---|---|---|
| root | `npm run dev` | backend with nodemon |
| root | `npm start` | backend with node |
| root | `npm run build` | installs everything and builds the frontend into `frontend/dist` |
| frontend | `npm run dev` / `build` / `preview` / `lint` | Vite dev server / production build / preview / ESLint |

**Alternative (single server):** run `npm run build`, then `npm start` with `NODE_ENV=production`. Express then serves `frontend/dist` and the API together on port 5000.

---

## 12. Docker

- **`Dockerfile`**: `node:22-alpine`. Installs production dependencies, copies `backend/`, and starts `node backend/server.js` on port 5000.
- **`docker-compose.yml`**:
  - `backend`: built from the Dockerfile. Reads secrets from `.env` at runtime, sets `MONGO_URI=mongodb://mongo:27017/mern-ecommerce`, and maps `${HOST_PORT:-5000}:5000`.
  - `mongo`: `mongo:7` with its cache limited to 0.25 GB so it fits on a 1 GB server. **It has no public port.** Data is kept in the `mongo-data` volume.
  - Both containers restart automatically (`unless-stopped`).

```bash
docker compose up -d --build     # start / rebuild
docker compose logs -f backend   # follow logs
docker compose ps                # status
docker compose down              # stop (data is kept in the volume)
```

---

## 13. Deployment on AWS

Full details are in **[`DEPLOYMENT.md`](DEPLOYMENT.md)**. Summary:

| Piece | Where |
|---|---|
| Frontend | S3 bucket `mern-ecommerce-frontend-080426581226` (private) |
| Backend + MongoDB | EC2 `t4g.micro` `mern-backend` (Amazon Linux 2023, ARM), Docker Compose |
| CDN / HTTPS | CloudFront `d7ec05s2lu49p.cloudfront.net`: `/api/*` goes to EC2:5000, everything else goes to S3. The `mern-spa-rewrite` function handles React routes. |
| Security | Port 5000 is open only to CloudFront, SSH only to the owner's IP, and MongoDB is never exposed |
| Region / cost | `ap-southeast-2` (Sydney), AWS **Free plan**, using credits only |

---

## 14. Changes made to the original project

The original project comes from a YouTube tutorial (see `README.md`). These changes were made for deployment:

1. **Removed Redis (Upstash):**
   - Refresh tokens moved from Redis to `User.refreshToken`, with `select: false`.
   - The featured-products cache was removed. Featured products now come straight from MongoDB with `.lean()`.
   - Deleted `backend/lib/redis.js` and removed the `ioredis` dependency.
2. Added the **`Dockerfile`, `docker-compose.yml`, `.dockerignore` and `.env.example`**.
3. Deployed to **AWS** (S3 + CloudFront + EC2).
4. Added **`DEPLOYMENT.md`** and this **`PROJECT_GUIDE.md`**.

---

## 15. Known limitations and ideas

These come from the original tutorial code. They are acceptable for a demo but worth knowing about:

- **The client sends the prices for checkout.** `create-checkout-session` trusts `product.price` from the request body. A real store should look up prices from the database by product ID.
- **The gift coupon is created when the checkout session starts**, not after payment succeeds, so a user can earn a coupon without paying.
- **The order is confirmed from the success page**, not from a Stripe webhook. If the user closes the tab before that page loads, no Order is saved. A webhook (`checkout.session.completed`) is more reliable.
- `stripe.redirectToCheckout` is deprecated in newer Stripe.js versions. Newer code redirects to `session.url` instead.
- The Stripe publishable key is hard-coded instead of coming from a Vite environment variable (`VITE_STRIPE_PUBLISHABLE_KEY`).
- There is no product editing, stock tracking, order history page, password reset or email verification.
- "Recommendations" are just 4 random products.
- There are no automated tests.
- Products are hard-limited to 7 categories (defined in `HomePage.jsx` and `CreateProductForm.jsx`).

---

## 16. Glossary

| Term | Meaning |
|---|---|
| **MERN** | MongoDB, Express, React, Node.js |
| **JWT** | JSON Web Token: a signed string proving who the user is |
| **Access / refresh token** | short-lived proof of login / long-lived token used to get a new access token |
| **httpOnly cookie** | a cookie that JavaScript can't read, which protects it from XSS |
| **Zustand** | a small React state-management library |
| **Mongoose** | a MongoDB object modelling library (schemas, validation, hooks) |
| **Aggregation** | a MongoDB pipeline for grouping and calculating data (used in analytics) |
| **Stripe Checkout** | a payment page hosted by Stripe |
| **Cloudinary** | a hosted image storage service |
| **Docker / Compose** | packages the app into containers / runs several containers together |
| **EC2** | a virtual server on AWS |
| **S3** | AWS file storage, used here for the website files |
| **CloudFront** | AWS CDN that provides HTTPS and routes `/api` to the backend |
| **OAC** | Origin Access Control: lets only CloudFront read the private S3 bucket |
| **SPA** | Single-Page Application: one HTML page, with routing done by React |
