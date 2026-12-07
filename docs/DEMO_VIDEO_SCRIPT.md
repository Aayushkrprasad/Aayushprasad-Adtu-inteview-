# CareBook — 2-Minute Demo Video Script

**Target Duration:** ~120 seconds (keep terminals & app open beforehand)

1. **0:00 – 0:20 | Intro & Architecture**
   - Show repo structure (`mobile/` Flutter + `backend/` AWS SAM Node.js 20, DynamoDB, S3, zero EC2) and `backend/template.yaml`.
   - Mention 5 mandatory traps covered.

2. **0:20 – 0:45 | Screen 1 (Doctors Search, Filter & 200-Record Pagination)**
   - Login on Flutter app (`patient01@carebook.com`), show `Showing 1–10 of 200 (Page 1 / 20)`.
   - Click `Next` → Page 2 (`11–20 of 200`), filter by `Cardio` / search `Rohan`.
   - Tap `Dr. Ananya Sharma` card to show **Doctor Profile** (stats, clinic address, 5-day schedule).

3. **0:45 – 1:15 | Screen 2 (Trap 1 & Trap 2: Past Dates, "Slot Not Available", Idempotency)**
   - Try selecting `10:30 AM (Booked)` → show **`"Slot Not Available"`**.
   - Select `09:00 AM`, enter reason, pick Payment method, tap **Confirm & Pay** → show **Booking Confirmed!** receipt (`CB-...`).
   - Show automated `npm test` terminal proving 10-way idempotency & 10-way concurrent race (`1` win, `9` `"Slot Not Available"`, `availableCount = 0`).

4. **1:15 – 1:45 | Screen 3 (Trap 3, 4 & 5: Role Check, Status Flow, S3 2MB PDF/JPG)**
   - In Patient `My Appointments`, show `BOOKED` status & lock message: `"Prescription / ID Proof unlocks after CONFIRMED"`.
   - Logout → Login as `doctor01@carebook.com` → show **Doctor Dashboard**.
   - Tap **Confirm** (`BOOKED → CONFIRMED`), show **Upload Rx (PDF/JPG)** unlocked, upload a PDF/JPG (`<= 2 MB`), tap **Mark Completed** (`CONFIRMED → COMPLETED`).
   - Show `npm test` output for `403 Access Denied` and `409` status-jump rejection.

5. **1:45 – 2:00 | Wrap-Up**
   - Show GitHub repo with 11+ commits, `README.md`, `MISTAKES.md`, and Android APK output (`app-release.apk`).
