# Antigravity Master Prompt — Complete CareBook Doctor Appointment App

You are a senior React Native + AWS serverless engineer. Continue from the existing CareBook starter project in this folder. Keep the selected topic **Mini Doctor Appointment App**. Do not switch to grocery, banking, or another problem.

## Assignment context
Junior Software Engineer selection task. Build a mobile application with working source code and Android APK. The chosen problem is **C. Mini Doctor Appointment App**.

The assignment's required behavior:
- Patient books a slot.
- Doctor confirms or cancels.
- If the slot is booked, show **"Slot Not Available"**.
- Status only: `Booked -> Confirmed -> Completed / Cancelled`.
- No double booking.
- Prescription only after Confirmed.

## Technology
- Mobile: React Native + Expo + TypeScript.
- Backend: AWS API Gateway + AWS Lambda (Node.js 20).
- Database: DynamoDB.
- File storage: S3 (doctor profile images and prescription uploads).
- AWS SAM for deployment.
- EC2 is NOT permitted.

## Required mobile experience
Build polished, responsive Android app with:
1. Patient onboarding/login and profile.
2. Doctor directory with specialty search, doctor profile, experience, fee and available slots.
3. Appointment booking: select doctor, date, available slot and reason for visit.
4. My Appointments: upcoming/past, status timeline, cancel action when allowed.
5. Doctor dashboard: today's requests, confirm/cancel, mark completed.
6. Prescription upload/view only after appointment is CONFIRMED (enforce this on backend).
7. Loading, empty, error, validation and confirmation states.

Use clear role-based navigation for Patient and Doctor. Demo login may be used only if real Cognito integration cannot be finished; document that limitation honestly. Never trust a role sent by the client.

## Required API design
- `GET /doctors?q=&specialty=&limit=&nextToken=`
- `GET /doctors/{doctorId}`
- `GET /doctors/{doctorId}/slots?date=YYYY-MM-DD`
- `POST /appointments`
- `GET /appointments/mine`
- `GET /appointments/doctor`
- `PATCH /appointments/{appointmentId}/status`
- `POST /appointments/{appointmentId}/prescription-upload-url`
- `GET /appointments/{appointmentId}/prescription`

## Exact status rules
- `BOOKED -> CONFIRMED`
- `BOOKED -> CANCELLED`
- `CONFIRMED -> COMPLETED`
- `CONFIRMED -> CANCELLED`
- No transitions from COMPLETED or CANCELLED.
- Return HTTP 409 for invalid transitions or unavailable slots.
- UI labels may display Booked / Confirmed / Completed / Cancelled, but API values should be consistent.

## Critical five traps — mandatory
1. **No duplicate:** prevent double booking from double taps/retries with idempotency key persisted server-side. Repeated request with same key returns original appointment.
2. **No double booking:** doctor/date/slot can be reserved only once. Use DynamoDB conditional transaction to reserve slot and create appointment atomically. If either fails, neither should persist. Return exact "Slot Not Available" message for already-reserved slot.
3. **Role check:** patient may only see/cancel their own appointments; doctor may only see/manage appointments assigned to their doctor identity. Derive role and IDs from verified JWT claims, never request body.
4. **Status flow:** enforce state transitions server-side and use conditional update requiring previous status to prevent races.
5. **Search + pagination + upload:** implement doctor search, paginated appointment queries, S3 pre-signed prescription upload/download with file type and size validation. Prescription must be inaccessible until appointment status is CONFIRMED or later, per assignment wording.

## AWS backend
- DynamoDB tables: Doctors, Slots, Appointments, IdempotencyKeys (or equivalent).
- Store appointmentId, patientId, doctorId, date, slot, reason, status, createdAt, updatedAt.
- API Gateway with Cognito/JWT authorizer. If using demo auth, isolate it and never deploy it as production security.
- Lambda least-privilege IAM roles.
- S3 private bucket; block public access; use short-lived presigned URLs.
- Add CORS and environment configuration.
- Do not use EC2.
- Seed doctors and future available slots with a script.

## Quality requirements
- Modular structure: screens, components, navigation, services, hooks, types, backend handlers.
- Use typed API client, timeout handling and clear user-facing errors.
- Add unit/integration tests for slot collision, idempotency, ownership, status transitions and prescription authorization.
- Add `README.md`, `MISTAKES.md`, `.env.example`, API documentation and build instructions.
- Keep local demo mode clearly marked; do not pretend local state is AWS persistence.
- Validate dates/slots and prevent booking past dates.
- No hardcoded AWS credentials.

## Deliverables
- Complete runnable mobile source.
- AWS SAM backend and Lambda source.
- Seed data for doctors and appointment slots.
- Tests and commands.
- APK build configuration and exact EAS build steps.
- Clear list of deployed vs not-yet-deployed features.

## Execution instructions
1. Inspect the starter repository and list incomplete requirements.
2. Implement the backend's slot reservation transaction, idempotency, authorization, state machine, pagination and S3 presigned upload.
3. Connect the app to the API and retain a clearly labeled demo mode.
4. Add tests; run typecheck and build checks; fix errors.
5. Update README and MISTAKES.md honestly.
6. Never claim APK generated, AWS deployed, tests passed or Git commits created unless verified.
7. Make at least 10 meaningful commits only if Git is initialized and user identity is configured; never fabricate commits.

Start working now. Do not ask me to select the topic again.
