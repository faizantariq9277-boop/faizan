# Social Connect

Dark neon social app. Next.js 15 + TypeScript + Supabase. Urdu (RTL) and English.

## Setup (all free)
1. Create a free project at supabase.com.
2. SQL Editor -> paste `supabase/migrations/001_schema.sql` -> Run.
3. Authentication -> URL Configuration: add your site URL and your Vercel URL as Site URL and Redirect URLs.
   For quick testing you may turn off "Confirm email" (Authentication -> Providers -> Email).
4. Copy `.env.example` to `.env.local` and fill in the Supabase URL and anon key (Project Settings -> API).
5. `npm install` then `npm run dev` -> http://localhost:3000
6. Sign up, then make yourself admin in the SQL Editor:
   `update profiles set role = 'admin' where username = 'yourusername';`

## Deploy
Push to GitHub, import the repo on vercel.com, add the same env variables, Deploy.

## Notes
- Security is enforced by Row Level Security in the database.
- Premium is activated by an admin (Admin -> Premium) after the user submits a payment reference.
- Free Supabase plan: 1 GB storage. Video limit is 25 MB (50 MB for premium).
