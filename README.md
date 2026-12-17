# Classroom Noticeboard

A friendly classroom social board built with plain HTML/CSS/JavaScript, Supabase Auth + Postgres + Realtime, and Vercel.

## Features
- Email/password registration and login
- The first successful registration becomes the admin (serialized database trigger)
- Class feed, posts, @mentions, comments, reactions, notifications and reporting
- Admin role management and report review
- Row Level Security on all exposed tables

## Setup
1. The Supabase project is already created: `classroom-noticeboard` (`uzqizfwvrpwnuldloyxg`) in Singapore (`ap-southeast-1`).
2. In the Supabase SQL Editor, run the complete script at [supabase/setup.sql](supabase/setup.sql).
3. In Supabase Project Settings → API, copy the Project URL and publishable key.
4. The live app is already connected to the new project's URL and publishable key in `index.html`.
5. Vercel is linked to this repository and deploys automatically from `main`.
6. In Supabase Dashboard → Authentication → URL Configuration, set Site URL to `https://classroom-notice-board.vercel.app` and add `https://classroom-notice-board.vercel.app/**` to the Redirect URLs allow list. This ensures confirmation links return to the board.

## Important security notes
- Only the Supabase publishable key belongs in browser code. Never place a service-role or secret key in `index.html`.
- The first-account admin assignment is enforced in Postgres, not browser code or editable signup metadata.
- All application tables have RLS enabled. Review Supabase Security Advisor before inviting classmates.
- Decide whether to enable email confirmation and restrict account creation to your classroom before sharing the site.

## Hosting
Vercel project is connected to `winstonwhang5-svg/classroom-notice-board` on `main`.
