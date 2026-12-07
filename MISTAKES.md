# Critical traps / test checklist

1. **No duplicate booking:** same patient retry / double tap must not create two appointments. Persist and enforce idempotency key.
2. **No double-booking:** one doctor/date/slot can be reserved once. Use a DynamoDB transaction and conditional slot update.
3. **Role check:** patient can access only their own appointments; doctor can access only appointments assigned to their doctor ID. Derive role and IDs from verified JWT claims.
4. **Status flow:** BOOKED -> CONFIRMED -> COMPLETED; cancellation only before COMPLETED. Enforce previous-state condition on backend.
5. **Search + pagination + upload:** doctor search and paginated appointments; secure S3 pre-signed upload with content-type and size validation.

The scaffold contains demo UI and illustrative backend handlers. Complete Cognito/JWT authorizer wiring, idempotency persistence, slot seed data, full pagination, S3 upload handler, and tests before claiming production readiness.
