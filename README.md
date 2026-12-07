# CareBook — Mini Doctor Appointment App

**Selected Problem:** **C. Mini Doctor Appointment App**  
**Mobile & Web Client:** Flutter (Android APK + Web preview)  
**Serverless Backend:** AWS API Gateway + AWS Lambda (Node.js 20) + Amazon DynamoDB + Amazon S3 (deployed via AWS SAM — **zero EC2**)

> **Status & Honesty Note:** All backend Lambda handlers, DynamoDB transactions, S3 pre-signed URL logic, 200-doctor seed generator, local HTTP dev server, Flutter UI, automated tests, and Android release APK build are verified locally. Cloud deployment (`sam deploy`) requires AWS CLI + SAM CLI installation and AWS credentials (`aws configure`) on the machine.

---

## Mobile Screens & User Flow

1. **Auth (`Login | Register | Continue with Google` + Demo Accounts)**
   - Role toggle (`Patient` / `Doctor`), server-side role resolution from verified JWT claims, self-registration (`POST /auth/register` always assigns `patient`), and an editable Profile sheet (`PT` / `DR` avatar).
2. **Screen 1 — Doctors Directory + Doctor Profile**
   - Search by name/specialty/clinic, filter chips (`All`, `General`, `Cardio`, `Derm`, `Ortho`, `Pediatric`), `Showing 1–10 of 200 (Page X / 20)`, cursor pagination (`< Prev | Next >`), and full `Doctor Profile` view (stats row, clinic location, 5-day horizontal date strip, live slot grid).
3. **Screen 2 — Book Appointment & Confirm/Pay**
   - Past dates blocked client- and server-side, booked slots show **`Booked`** and **`"Slot Not Available"`** on selection/conflict, reason validation, optional PDF/JPG attachment (`<= 2 MB`), fee breakdown (`Consultation + Booking Fee ₹0 = Total`), payment mode (`Cash at Clinic` / `UPI / Card Demo`), `Idempotency-Key` protection, and `Booking Confirmed!` receipt dialog.
4. **Screen 3 — My Appointments & Doctor Dashboard**
   - Filter pills (`All`, `Upcoming`, `Past`), 3-step visual timeline (`Booked → Confirmed → Completed`), Patient `Cancel` (releasing slot atomically), Doctor `Confirm` / `Cancel` / `Mark Completed`, and S3 pre-signed **Upload / View Prescription & ID Proof** locked until `CONFIRMED` or later.

---

## Five Mandatory Traps — How They Are Enforced

| # | Trap | Enforcement |
|---|---|---|
| 1 | **No Duplicate** | Client sends `Idempotency-Key`; backend stores `${patientId}#${key}` + SHA-256 `requestHash` in `CareBookIdempotencyKeys` (with TTL). Duplicate taps return the original appointment (`idempotentReplay: true`); mismatched payload reuse returns `409`. |
| 2 | **No Double Booking & No Negative** | `CareBookSlots` tracks `availableCount` (`1` free, `0` booked). `TransactWriteCommand` enforces `available = true AND availableCount >= 1` and decrements atomically. Second patient gets HTTP `409` `"Slot Not Available"`; count never goes `< 0`. |
| 3 | **Role Check (`Access Denied`)** | Identity and role (`patient` / `doctor`) come strictly from verified JWT claims (`cognito` or isolated `DEMO_JWT_SECRET` HMAC JWT). Patients calling `/appointments/doctor` or attempting `CONFIRMED`/`COMPLETED` get HTTP `403` `"Access Denied"`. |
| 4 | **Status Flow** | Strict transitions (`BOOKED → CONFIRMED \| CANCELLED`, `CONFIRMED → COMPLETED \| CANCELLED`) enforced server-side with DynamoDB `ConditionExpression: '#s = :old'`. Invalid jumps return `409`. Cancelling releases the slot back to `availableCount = 1`. |
| 5 | **Search + Pagination + Upload** | 200 seeded doctors + slots across 5 days, cursor-paginated at **10/page** (`CatalogIndex` & `SpecialtyIndex` GSIs). S3 pre-signed upload/download validates `application/pdf` or `image/jpeg`, `1 B – 2 MB`, `status >= CONFIRMED`, and `HeadObject` existence. |

---

## API Documentation

| Method | Endpoint | Auth / Role | Description |
|---|---|---|---|
| `POST` | `/auth/login` | Public | Login with email/password; returns signed JWT + user profile |
| `POST` | `/auth/register` | Public | Patient registration (`scrypt` hashed password, `role: 'patient'` only) |
| `POST` | `/auth/google` | Public | Google `idToken` verification (or isolated demo Google picker when `GOOGLE_CLIENT_ID` is unset) |
| `GET` | `/auth/me` | Bearer JWT | Return verified caller identity |
| `GET` | `/doctors` | Public | Search (`q`), filter (`specialty`), paginate (`limit=10`, `nextToken`) |
| `GET` | `/doctors/{doctorId}` | Public | Single doctor profile |
| `GET` | `/doctors/{doctorId}/slots?date=YYYY-MM-DD` | Public | Sorted slots for doctor & date |
| `POST` | `/appointments` | `patient` | Atomic + idempotent appointment booking (`Idempotency-Key`) |
| `GET` | `/appointments/mine` | `patient` | Paginated (`limit=10`, `nextToken`, `filter`) patient appointments |
| `GET` | `/appointments/doctor` | `doctor` | Paginated assigned doctor appointments (`403 Access Denied` for patients) |
| `PATCH` | `/appointments/{appointmentId}/status` | Owner / Doctor | State-machine transition (`CONFIRMED`, `COMPLETED`, `CANCELLED`) |
| `DELETE` | `/appointments/{appointmentId}` | Owner / Doctor | Cancel appointment and atomically release slot |
| `POST` | `/appointments/{appointmentId}/prescription-upload-url` | Owner / Doctor | Issue 300s S3 `PUT` URL (`PDF`/`JPG`, `<= 2 MB`, requires `CONFIRMED`+) |
| `GET` | `/appointments/{appointmentId}/prescription` | Owner / Doctor | Verify S3 object (`HeadObject`) and issue 300s S3 `GET` URL |

---

## Run Locally (Full Stack Without AWS)

### 1. Start Local Lambda API Server (`http://localhost:3001`)
```powershell
cd backend
npm install
npm test      # Runs 12/12 unit, concurrency stress, and HTTP E2E tests
npm run dev   # Starts local server with 200 seeded doctors + slots
```

### 2. Run Flutter App (Chrome or Android)
```powershell
cd mobile
flutter pub get
flutter analyze
flutter test                # Runs 6/6 widget & trap tests
flutter run -d chrome       # Live preview in Chrome
```
> Use the top-right `DEMO MODE (Local)` chip to toggle between offline Demo Mode and `http://localhost:3001` (or `http://10.0.2.2:3001` on Android Emulator, or your AWS `ApiUrl`).

---

## Deploy AWS Backend (Zero EC2 — AWS SAM)

Prerequisites: AWS CLI v2, AWS SAM CLI, and `aws configure` credentials.
```powershell
cd backend
sam build
sam deploy --guided
# Provide stack name (carebook-api), region (e.g. ap-south-1), and a >=24-char DemoJwtSecret

$env:AWS_REGION="ap-south-1"
npm run seed   # Seeds 200 doctors + 6,000 future slots into DynamoDB
```

---

## Build Android APK

```powershell
cd mobile
# Local / Demo-enabled APK (configurable in-app via Settings icon):
flutter build apk --release

# Or bake a deployed AWS API Gateway URL directly into the APK:
flutter build apk --release --dart-define=API_URL=https://YOUR_API_ID.execute-api.YOUR_REGION.amazonaws.com/Prod
```
Output APK path: `mobile/build/app/outputs/flutter-apk/app-release.apk`.

---

## Verified vs. Not-Yet-Deployed Checklist

- **Verified Locally:**
  - `backend`: `npm test` (**12/12 passing** — auth, 200-doctor pagination, idempotency burst, 10-way slot race, `"Slot Not Available"`, `403 Access Denied`, state transitions, 2 MB PDF/JPG boundaries, `HeadObject`, HTTP E2E).
  - `mobile`: `flutter analyze` (**0 issues**), `flutter test` (**6/6 passing**), Chrome web UI tested across all screens (`screenshot/hour 3/`).
  - Android APK build (`flutter build apk --release`).
- **Not Yet Deployed to Live AWS Account (Requires Local AWS CLI/SAM CLI + IAM Credentials):**
  - `sam deploy` stack creation in AWS CloudFormation, live DynamoDB seeding (`npm run seed`), and live Amazon Cognito User Pool / Google Cloud OAuth `GOOGLE_CLIENT_ID` wiring (currently isolated behind `DEMO_JWT_SECRET` HMAC auth and clearly marked Demo Google picker when `GOOGLE_CLIENT_ID` is unset).
