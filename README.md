# Royal Threadline — Football Jersey E-Commerce

<img width="1903" height="920" alt="image" src="https://github.com/user-attachments/assets/3c277309-1fe0-4f20-8b2a-3157f7461262" />


Royal Threadline is a full-stack storefront for football jerseys, with a responsive React and TypeScript interface and Supabase services for authentication, catalog data, and order workflows.

**Live website:** [royalthreadline.vercel.app](https://royalthreadline.vercel.app/)

## Highlights

- Storefront routes for team collections, products, search, cart, and customer accounts
- Email and password authentication with account recovery
- Responsive design system and theme styling
- Supabase PostgreSQL schema with row-level security
- Server-side order and stock handling represented in the selected SQL examples
- Admin workflows for catalog and order management in the production application

## Technologies

React 18 · TypeScript · Vite · Tailwind CSS · React Router · Supabase Auth · PostgreSQL

## Showcase contents

This repository contains selected files that illustrate the project’s entry point, routes, styling, account authentication, branding, and database design. It is a portfolio showcase, **not the complete production source code** and not a standalone runnable copy. Many production components, services, Edge Functions, deployment configuration, and dependencies are intentionally omitted.

```text
src/
  main.tsx
  App.tsx
  index.css
  contexts/AuthContext.tsx
  lib/supabase.ts
  pages/About.tsx
  pages/Login.tsx
  pages/Signup.tsx
  types/database.ts
public/assets/brand/
  logo.png
  favicon-256.png
  banner.jpg
supabase/migrations/
  0001_schema.sql                         # core tables and enums
  0003_rls_policies.sql                   # row-level access policies
  0005_database_security_foundation.sql   # security and payment evidence foundations
  0006_atomic_order_inventory.sql         # server-side inventory/order operations
```

The source project has no `portfolio.ts`, `signin.tsx`, or `signout.tsx`. The actual entry file is `src/main.tsx`; account sign-in and sign-up pages are `Login.tsx` and `Signup.tsx`, while `AuthContext.tsx` contains sign-in, sign-up, and sign-out behavior.

## Database overview

The selected migrations show a relational model for profiles, teams, products, sizes, carts, wishlists, orders, and payments. Row-level security restricts customer data to its owner and reserves administrative changes for authorized users. Later selected migrations demonstrate server-side stock validation and order operations.

The showcase copy of `0001_schema.sql` intentionally omits the production store settings seed, including contact and payment identifiers. Other private configuration, environment files, Supabase credentials, and backend functions are not included.

## Screenshots

Genuine website screenshots were not available during preparation, so no screenshots are included. To complete this section, provide captures of:

1. The homepage at desktop width
2. A collection or product detail page
3. The sign-in page or customer account view
4. Optionally, the admin dashboard with customer and order details removed or blurred

## Scope and deployment

This repository is intended for portfolio review. It is separate from the official production repository and contains no deployment configuration or automated deployment setup.
