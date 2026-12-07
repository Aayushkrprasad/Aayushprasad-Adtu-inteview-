# CareBook — Critical Traps, Mistakes Log & Verification Checklist

## 1. Five Mandatory Traps Verification

1. **No Duplicate Booking:**
   - Enforced via `CareBookIdempotencyKeys` (`${patientId}#${idempotencyKey}` + SHA-256 `requestHash`) inside the DynamoDB `TransactWriteCommand`.
   - Verified by 10-way concurrent `Promise.all` burst test (`backend/tests/traps.stress.test.js`) and payload-mismatch `409` rejection test.
2. **No Double Booking & No Negative (`availableCount < 0`):**
   - `CareBookSlots` stores `availableCount` (`1` free, `0` booked). Transaction condition `attribute_exists(slotId) AND available = :true AND availableCount >= :one` guarantees `availableCount` never goes negative and returns exact HTTP `409` `"Slot Not Available"`.
   - Verified by 10-patient concurrent race test (`1` wins `201`, `9` get `409 "Slot Not Available"`).
3. **Role Check (`Access Denied`):**
   - Identity (`sub`, `role`, `doctorId`) comes strictly from verified JWT claims — never request body or client headers.
   - Patient calling `GET /appointments/doctor` or trying `CONFIRMED`/`COMPLETED`, or unrelated doctors/patients accessing another user's appointment, receive HTTP `403` `"Access Denied"`.
4. **Status Flow (`BOOKED → CONFIRMED → COMPLETED / CANCELLED`):**
   - Server-side transition map + DynamoDB `ConditionExpression: '#s = :old'` blocks invalid jumps (e.g., `BOOKED → COMPLETED` returns `409`) and terminal state edits.
   - Cancelling atomically releases the slot (`availableCount = 1, available = true`).
5. **Search + Pagination (200 Records, 10/page) + S3 Upload (`<= 2 MB`, `PDF`/`JPG`):**
   - `CatalogIndex` and `SpecialtyIndex` GSIs return deterministic sorted doctors (`doc-001`..`doc-200`) at `10/page` (`20` pages total) with `nextToken` cursor pagination and `total` count.
   - Prescription / ID proof endpoints enforce `status IN ('CONFIRMED', 'COMPLETED')`, MIME `application/pdf` or `image/jpeg`, size `1 .. 2,097,152` bytes, private S3 bucket (`PublicAccessBlockConfiguration`), and `HeadObject` existence before returning a download URL.

---

## 2. Real Bugs & Engineering Mistakes Caught During Build

1. **`DEMO_JWT_SECRET` unsafe default (`backend/src/lib/auth.js`, `backend/template.yaml`):**
   - *Mistake:* Starter SAM template had a hardcoded default secret string.
   - *Fix:* Removed the default in `template.yaml` (`MinLength: 24`) and added a runtime guard in `auth.js` that throws if `AWS_LAMBDA_FUNCTION_NAME` is set with a weak/default secret.
2. **Partial slot seeding (`backend/scripts/seed.js`):**
   - *Mistake:* Initially seeded slots for only the first `50` doctors while seeding `200` doctors, which would leave doctors `51–200` with empty slot lists.
   - *Fix:* Updated `seed.js` to seed slots for all `200` doctors (`doctorLimit: 200`).
3. **Ghost S3 prescription URLs (`backend/src/prescriptions.js`):**
   - *Mistake:* Writing `prescriptionKey` on presign generation meant `GET /prescription` could issue a download URL even if the client never completed the `PUT` upload to S3.
   - *Fix:* Added `HeadObjectCommand` (`objectVerifier`) check in `getPrescription` returning `404` until the object actually exists in S3.
4. **SAM packaging with `CodeUri: src/` (`backend/src/package.json`):**
   - *Mistake:* Dependencies were only in `backend/package.json`, whereas `template.yaml` sets `CodeUri: src/`, so `sam build` wouldn't bundle `@aws-sdk/s3-request-presigner`.
   - *Fix:* Added `backend/src/package.json` with runtime dependencies.
5. **Flutter `file_picker` v13 breaking API & spinner behind receipt dialog (`mobile/lib/`):**
   - *Mistake:* `file_picker` 13.5.0 removed `withData` / `FilePickerResult.files` in favor of `FilePicker.pickFile()` + `PlatformFile.readAsBytes()`. Also, `_submitting = true` stayed active while `AlertDialog` was open, causing `pumpAndSettle()` timeouts in widget tests.
   - *Fix:* Created shared `pickValidatedDocument()` helper using `PlatformFile.readAsBytes()`, and cleared `_submitting = false` before opening the booking confirmation dialog.

6. **DynamoDB `catalog` reserved keyword on real AWS (`backend/src/doctors.js`):**
   - *Mistake:* `memoryDb.js` allowed `KeyConditionExpression: 'catalog = :k'`, whereas live AWS DynamoDB rejected `catalog` as a reserved keyword (`500`).
   - *Fix:* Aliased key attribute as `#idxKey = :k` via `ExpressionAttributeNames` in `doctors.js` and verified `200` response against live AWS API Gateway.

---

## 3. Known Limitations (Honest Disclosure)

- **Demo Auth vs. Amazon Cognito:** `/auth/login`, `/auth/register`, and `/auth/google` use an isolated HMAC-SHA256 JWT (`DemoJwtSecret` configured via `sam deploy`) + `CareBookUsers` DynamoDB table (and a Demo Google picker when `GOOGLE_CLIENT_ID` is unset). Replace with an Amazon Cognito Authorizer in `template.yaml` before production use.
