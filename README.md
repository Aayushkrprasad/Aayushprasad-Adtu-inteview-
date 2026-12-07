# CareBook — Doctor Appointment Mobile App

Starter project for the Cybernetics Junior Software Engineer mobile-app assignment.

## Selected problem
**C. Mini Doctor Appointment App** — patients browse doctors, book appointment slots, and doctors confirm or cancel appointments.

## Stack
- React Native + Expo + TypeScript
- AWS API Gateway + AWS Lambda (Node.js 20)
- Amazon DynamoDB for doctors, slots and appointments
- Amazon S3 for doctor profile images / optional prescription uploads
- AWS SAM for backend deployment

> This is a starter scaffold, not a completed production deployment. The mobile UI currently uses local demo data until you configure and deploy the API.

## Mobile screens
1. **Doctors** — searchable doctor list, specialty, experience, consultation fee and availability.
2. **Book** — choose doctor, date and available slot, enter reason, confirm appointment.
3. **My Appointments** — upcoming/past appointments and status.

The role selector lets you preview Patient and Doctor workflows. Add verified authentication and server-side role/ownership checks before submission.

## Run mobile app
```bash
npm install
npx expo start
```
Scan the QR code with Expo Go.

## Build Android APK
```bash
npm install -g eas-cli
eas login
eas build:configure
eas build --platform android --profile preview
```
The `preview` profile in `eas.json` is configured for an APK.

## Deploy AWS backend
Prerequisites: AWS CLI configured, AWS SAM CLI installed, Node.js 20+.
```bash
cd backend
npm install
sam build
sam deploy --guided
```
Copy the API endpoint into `.env` as `EXPO_PUBLIC_API_URL`. Configure S3 bucket and authentication authorizer before production use. Never commit AWS keys or secrets.

## Mandatory assignment rules
- One doctor + one date + one slot can have only one confirmed appointment.
- Prevent double-booking using DynamoDB conditional writes / transactions.
- Status flow: `BOOKED -> CONFIRMED -> COMPLETED`; cancellation is allowed only before completion.
- Reject "Not Available" slots and all invalid status jumps.
- A doctor may only manage their own appointments; a patient may only view/manage their own appointments.
- Search and pagination for doctors/appointments.
- Optional prescription/document upload must use pre-signed S3 URLs with file type and size validation.

## Before submitting
- Replace demo data with deployed API calls.
- Add tests for the five traps in `MISTAKES.md`.
- Add at least 10 meaningful Git commits; do not fake commit history.
- Record actual elapsed time honestly.
- Add screenshots, demo video, API details and APK link to your submission email.
