# Civio tutor listings and UPI bookings

## 1. Publish on GitHub Pages
Upload `index.html`, `tutor_listings.json`, `assets/tutors/`, `assets/payments/civio-upi.png`, and `supabase/tutor_bookings.sql` into the existing Civio repo. Preserve your working `config.js` and other files. Do not upload `.git/`.

## 2. Create database
In your existing Supabase project, open SQL Editor, paste `supabase/tutor_bookings.sql`, and Run. This creates the booking table with row-level security. Sign in with a confirmed email to book.

## 3. Add tutors without changing HTML
Open `tutor_listings.json`, copy an object, give it a unique `id`, and change its title, topic, teacher, notes and thumbnail. Put your image in `assets/tutors/` and set `thumbnail` to its path, e.g. `assets/tutors/chemistry.jpg`. Keep the JSON a valid array, with commas between objects. Commit both files to GitHub. The existing hard-coded demo lessons remain as before; this JSON adds new lessons.

## 4. Payment and booking flow
Select date, start time (IST), duration 1–4 hours. The displayed amount is 45 INR per hour. Scan the provided QR or copy UPI ID, pay in your UPI app, and paste the actual UTR. Submitting creates a `pending` record in `public.tutor_bookings`. It does NOT prove payment. The site never marks a booking paid automatically based on a user-supplied UTR.

## 5. Verify and release Google Meet link
Check your bank/UPI transaction history independently against the submitted UTR, amount, and time. Open Supabase Table Editor -> `tutor_bookings`. For the corresponding record set `status` to `confirmed` and `meet_link` to your actual Google Meet URL in the same save. This URL is stored in Supabase, not in public HTML or JSON. Only the booking owner can read their record. They press `Check booking status` to see the link. For unsuccessful payments set status to `rejected` and leave meet_link empty. A Google Meet URL must be created by you; this project does not create Meet meetings automatically.

## Important limitations
This is a manual-verification payment workflow, NOT an automatic UPI payment gateway. A user can submit a fabricated UTR, so never approve without independent bank confirmation. The booking row is a pending payment claim, not a paid reservation. The current version does not implement tutor availability checks, cancellation/refunds, automatic conflict-free scheduling, or payment webhooks. To guarantee 'request only after verified payment' automatically, integrate a payment provider that supports server-side verification/webhooks, with a secure backend function. The UPI QR contains a personal receiving account; review whether you want that account used for business collections.
