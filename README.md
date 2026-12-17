# Classroom Noticeboard

A friendly classroom social board built with plain HTML/CSS/JavaScript, Supabase Auth + Postgres + Realtime, and Vercel.

## Features
- Email/password registration and login
- The first successful registration becomes the admin (serialized database trigger)
- Class feed, posts, @mentions, comments, reactions, notifications and reporting
- Admin role management and report review
- Row Level Security on all exposed tables

## Setup
1. Create a new Supabase project in the Singapore region (`ap-southeast-1`).
2. In the Supabase SQL Editor, run the complete script at [supabase/setup.sql](supabase/setup.sql).
3. In Supabase Project Settings → API, copy the Project URL and publishable key.
4. Replace `YOUR_SUPABASE_URL` and `YOUR_SUPABASE_PUBLISHABLE_KEY` near the top of the script in `index.html`.
5. Commit the change to `main`. Vercel is linked to this repository and will deploy automatically.
6. In Supabase Auth settings, set the Site URL to the Vercel production domain and add the preview domain(s) to the redirect allow list if email confirmation is enabled.

## Important security notes
- Only the Supabase publishable key belongs in browser code. Never place a service-role or secret key in `index.html`.
- The first-account admin assignment is enforced in Postgres, not browser code or editable signup metadata.
- All application tables have RLS enabled. Review Supabase Security Advisor before inviting classmates.
- Decide whether to enable email confirmation and restrict account creation to your classroom before sharing the site.

## Hosting
Vercel project is connected to `winstonwhang5-svg/classroom-notice-board` on `main`.
