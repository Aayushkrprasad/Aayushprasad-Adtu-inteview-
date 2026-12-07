# CareBook — Hour 1: DB Design, Screen Wireframes & Architecture

**Selected Problem:** C. Mini Doctor Appointment App  
**Client Stack:** Flutter (Android APK)  
**Backend Stack:** AWS API Gateway + AWS Lambda (Node.js 20) + Amazon DynamoDB + Amazon S3 (AWS SAM, zero EC2)

---

## 1. Paper Sketch / Screen Wireframes (3 Core Screens + Auth)

```text
+------------------------------------------+
| CareBook +                  [PT / DR]    |  <- Top Bar: Role badge + Sign Out
| Signed in: patient-01 (Patient)          |
+------------------------------------------+
|                                          |
|  SCREEN 1: DOCTORS                       |
|  [ Search doctor or specialty...     ]   |
|  [All] [General] [Cardio] [Derm] [Ortho] |
|  Showing 1-10 of 200 (Page 1 / 20)       |
|  +------------------------------------+  |
|  | [AS] Dr. Ananya Sharma       * 4.9 |  |
|  |      General Physician - 8 yrs     |  |
|  |      Rs. 500          [ Book Now ] |  |
|  +------------------------------------+  |
|  [ < Prev ]    Page 1 / 20    [ Next > ] |
+------------------------------------------+
|  [ Doctors ]   [ Book ]   [ Appointments]|
+------------------------------------------+

+------------------------------------------+
|  SCREEN 2: BOOK APPOINTMENT              |
|  Selected: Dr. Ananya Sharma (Rs. 500)   |
|  Date (YYYY-MM-DD): [ 2026-12-08 ]       |
|  (Past dates blocked client + server)    |
|  Available Slots:                        |
|  [09:00 AM] [10:30 AM (Booked)] [12:00]  |
|   ^ clicking booked -> "Slot Not Avail"  |
|  Reason for visit:                       |
|  [ Fever and cough for 2 days...       ] |
|  Optional ID Proof / Document (PDF/JPG): |
|  [ Attach <= 2MB ]                       |
|  [ Confirm Appointment (Idempotent) ]    |
+------------------------------------------+

+------------------------------------------+
|  SCREEN 3: APPOINTMENTS (PT / DR VIEW)   |
|  Filter: [ All ] [ Upcoming ] [ Past ]   |
|  +------------------------------------+  |
|  | CB-a1b2c3              [CONFIRMED] |  |
|  | Dr. Ananya Sharma                  |  |
|  | 2026-12-08  |  09:00 AM            |  |
|  | Timeline:                          |  |
|  | (o)Booked -> (o)Confirmed -> ( )Done| |
|  |------------------------------------|  |
|  | Patient actions: [Cancel]          |  |
|  | Doctor actions: [Confirm][Cancel]  |  |
|  |   (if Confirmed): [Mark Completed] |  |
|  | Prescription / ID Proof (S3 <=2MB):|  |
|  |   Locked until CONFIRMED           |  |
|  |   [Upload PDF/JPG] [View File]     |  |
|  +------------------------------------+  |
|  [ < Prev ]    Page 1 / N     [ Next > ] |
+------------------------------------------+
```

### Navigation & Role Flow
```mermaid
flowchart LR
    Login["Auth Gate (Patient / Doctor JWT)"] --> Tabs["3-Tab Shell"]
    Tabs --> S1["1. Doctors (Search + 10/page)"]
    S1 -->|Select Doctor| S2["2. Book Slot (Idempotent + Atomic)"]
    S2 -->|Booked| S3["3. Appointments & Dashboard"]
    S3 -->|Doctor Role| DocActions["Confirm / Cancel / Complete / Upload Rx"]
    S3 -->|Patient Role| PatActions["Cancel / View Rx / Upload ID Proof"]
    PatActions -.->|Attempt Doctor Action| Deny["403 Access Denied"]
```

---

## 2. DynamoDB & S3 Database Design

### Table 1: `CareBookDoctors`
- **PK:** `doctorId` (`S`, e.g., `doc-001`)
- **GSI (`SpecialtyIndex`):** PK `specialty` (`S`), SK `doctorId` (`S`)
- **Attributes:** `name`, `specialty`, `experienceYears`, `experienceLabel`, `fee`, `rating`, `initials`, `bio`, `active`, `createdAt`

### Table 2: `CareBookSlots`
- **PK:** `slotId` (`S`, format `${doctorId}#${date}#${slot}`)
- **GSI (`DoctorDateSlotsIndex`):** PK `doctorDate` (`S`, format `${doctorId}#${date}`), SK `slot` (`S`)
- **Attributes:** `doctorId`, `date` (`YYYY-MM-DD`), `slot` (e.g., `09:00 AM`), `availableCount` (`N`: `1` when free, `0` when booked — **never `< 0`**), `available` (`BOOL`), `appointmentId` (`S` or `null`), `updatedAt`

### Table 3: `CareBookAppointments`
- **PK:** `appointmentId` (`S`, UUID)
- **GSI (`PatientAppointments`):** PK `patientId` (`S`), SK `createdAt` (`S`)
- **GSI (`DoctorAppointments`):** PK `doctorId` (`S`), SK `createdAt` (`S`)
- **Attributes:** `appointmentId`, `patientId`, `patientName`, `doctorId`, `doctorName`, `specialty`, `fee`, `date`, `slot`, `reason`, `status` (`BOOKED | CONFIRMED | COMPLETED | CANCELLED`), `prescriptionKey` (`S`), `prescriptionFileName`, `prescriptionContentType`, `prescriptionSize`, `createdAt`, `updatedAt`

### Table 4: `CareBookIdempotencyKeys`
- **PK:** `idempotencyKey` (`S`, scoped as `${patientId}#${clientKey}`)
- **TTL:** `expiresAt` (`N`, epoch seconds)
- **Attributes:** `idempotencyKey`, `patientId`, `appointmentId`, `statusCode`, `responseBody`, `createdAt`, `expiresAt`

### S3 Bucket: `CareBookPrescriptionsBucket`
- **Access:** Private (`BlockPublicAcls: true`, `BlockPublicPolicy: true`, `IgnorePublicAcls: true`, `RestrictPublicBuckets: true`)
- **Key pattern:** `prescriptions/${appointmentId}/${uuid}.${ext}`
- **Validation (server-enforced):**
  - Allowed MIME types: `application/pdf`, `image/jpeg`
  - Max file size: `2 * 1024 * 1024` bytes (`2 MB`)
  - Authorization: Appointment must exist, belong to caller (patient or assigned doctor), and have `status` in `['CONFIRMED', 'COMPLETED']`

---

## 3. API Endpoints Contract

| Method | Path | Auth / Role | Purpose |
|---|---|---|---|
| `POST` | `/auth/login` | Public (isolated demo auth) | Issue signed JWT for demo Patient or Doctor (never trusts client-supplied arbitrary roles) |
| `GET` | `/doctors` | Public / Auth | Search (`q`), filter (`specialty`), paginate (`limit=10`, `nextToken`) |
| `GET` | `/doctors/{doctorId}` | Public / Auth | Single doctor profile |
| `GET` | `/doctors/{doctorId}/slots?date=YYYY-MM-DD` | Public / Auth | Slots for doctor on date with availability status |
| `POST` | `/appointments` | `patient` | Idempotent + atomic slot reservation (`TransactWrite`) |
| `GET` | `/appointments/mine` | `patient` | Paginated (`limit=10`, `nextToken`) patient appointments |
| `GET` | `/appointments/doctor` | `doctor` (`403 Access Denied` for `patient`) | Paginated (`limit=10`, `nextToken`) assigned doctor appointments |
| `PATCH` | `/appointments/{appointmentId}/status` | `patient` (`CANCELLED` only) / `doctor` (`CONFIRMED`, `CANCELLED`, `COMPLETED`) | Strict state machine + conditional DynamoDB update |
| `POST` | `/appointments/{appointmentId}/prescription-upload-url` | Assigned `doctor` or `patient` (when `CONFIRMED`+) | Validate PDF/JPG & `<= 2 MB`, return short-lived S3 PUT URL |
| `GET` | `/appointments/{appointmentId}/prescription` | Assigned `doctor` or owning `patient` (when `CONFIRMED`+) | Return short-lived S3 GET URL |

---

## 4. Mapping the 5 Mandatory Traps

1. **No Duplicate:** Server-side `CareBookIdempotencyKeys` check + conditional put in transaction. Repeated double-taps/retries with same key return the original appointment.
2. **No Double Booking & No Negative (`< 0`):** `CareBookSlots` stores `availableCount` (`1 -> 0`). `TransactWriteCommand` enforces `availableCount >= :one AND available = :true` and decrements `availableCount = availableCount - :one`. Concurrent/booked slot returns HTTP `409` with exact message `"Slot Not Available"`.
3. **Role Check (`Access Denied`):** Verified JWT claims determine `sub`, `role`, and `doctorId`. A patient calling doctor endpoints or trying to confirm/complete returns HTTP `403` with `"Access Denied"`.
4. **Status Flow:** Allowed transitions only: `BOOKED -> CONFIRMED | CANCELLED`, `CONFIRMED -> COMPLETED | CANCELLED`. No transitions out of `COMPLETED` or `CANCELLED`. Conditional update (`#s = :old`) prevents race conditions (`409`).
5. **Search + Pagination + Upload:** 200 seeded records (doctors + future slots), `10/page` cursor pagination (`nextToken`), and S3 pre-signed upload/download strictly enforcing `PDF`/`JPG`, `<= 2 MB`, and `status >= CONFIRMED`.

---

## 5. UI Visual Specification (Reference: `screenshot/architecture-wireframe.jpg`)

- **Palette:** Primary Indigo/Purple (`#5B3FE6`), Soft Lavender (`#EEF2FF`), Card White (`#FFFFFF`), Scaffold Background (`#F7F8FC`), Confirmed Green (`#16A34A`), Booked Blue (`#2563EB`), Completed Indigo (`#4F46E5`), Cancel Red (`#DC2626`).
- **Auth Screen:** Heart-pulse CareBook logo, `Patient` / `Doctor` role toggle pill, email + password (with eye visibility toggle), Login button, and quick **Demo Accounts** box (`patient01@carebook.com`, `doctor01@carebook.com`).
- **App Shell:** Top purple AppBar (`CareBook` + `PT`/`DR` circular badge + sign-out/menu) and 3-tab bottom navigation (`Doctors`, `Book`, `Appointments`).
- **Screen 1 (Doctors):** Search bar, specialty filter chips (`All`, `General`, `Cardio`, `Derm`, `Ortho`), summary label (`Showing 1–10 of 200 (Page X / Y)`), doctor cards (avatar/initials, name, specialty, years, star rating, ₹ fee, `Book Now`), and `< Prev | Page X / Y | Next >` pagination bar.
- **Screen 2 (Book Appointment):** Selected doctor header card, date selector (`YYYY-MM-DD`, past dates disallowed), slot grid (selected purple, booked greyed with `Booked` label & `"Slot Not Available"` feedback), multiline reason input, `Choose File (PDF/JPG, <= 2MB)` attachment button, and `Confirm Appointment` CTA.
- **Screen 3 (Appointments):** Filter pills (`All`, `Upcoming`, `Past`), appointment cards (`CB-...` ID, status badge, doctor/patient, date & slot), 3-step visual timeline (`Booked -> Confirmed -> Completed`), role-gated buttons (`Cancel`, `Confirm`, `Mark Completed`), and S3 `Upload` / `View Prescription` gated until `CONFIRMED`+.
