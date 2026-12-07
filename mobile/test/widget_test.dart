import 'package:carebook_app/config/api_config.dart';
import 'package:carebook_app/main.dart';
import 'package:carebook_app/models/carebook_models.dart';
import 'package:carebook_app/services/carebook_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Login -> Doctors 10/page pagination -> Book Slot Not Available -> Booking',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      CareBookApp(repository: CareBookRepository(config: ApiConfig(forceDemoMode: true))),
    );
    await tester.pumpAndSettle();

    // Login screen renders CareBook branding and demo patient email
    expect(find.text('CareBook'), findsOneWidget);
    expect(find.text('Doctor Appointment Made Easy'), findsOneWidget);

    await tester.tap(find.byKey(const Key('login-submit-button')));
    await tester.pumpAndSettle();

    // Screen 1: Doctors shows 1-10 of 200 (Page 1 / 20)
    expect(find.text('Showing 1–10 of 200 (Page 1 / 20)'), findsOneWidget);
    expect(find.text('Dr. Ananya Sharma'), findsOneWidget);

    // Next page -> Page 2 / 20
    await tester.tap(find.byKey(const Key('doctors-next-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Showing 11–20 of 200 (Page 2 / 20)'), findsOneWidget);

    // Back to Page 1 and Book Now on Dr. Ananya Sharma
    await tester.tap(find.byKey(const Key('doctors-prev-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('book-btn-doc-001')));
    await tester.pumpAndSettle();

    // Screen 2: tapping pre-booked 10:30 AM shows "Slot Not Available"
    await tester.tap(find.byKey(const Key('slot-chip-10:30 AM')));
    await tester.pumpAndSettle();
    expect(find.text('Slot Not Available'), findsOneWidget);

    // Select free slot 09:00 AM, enter reason, confirm
    await tester.tap(find.byKey(const Key('slot-chip-09:00 AM')));
    await tester.enterText(
      find.byKey(const Key('booking-reason-input')),
      'Fever and checkup',
    );
    await tester.ensureVisible(find.byKey(const Key('confirm-booking-btn')));
    await tester.tap(find.byKey(const Key('confirm-booking-btn')));
    await tester.pumpAndSettle();

    // Receipt confirmation dialog appears
    expect(find.text('Booking Confirmed!'), findsOneWidget);
    await tester.tap(find.text('View My Appointments'));
    await tester.pumpAndSettle();

    // Screen 3: Appointments tab shows created booking and CONFIRMED lock
    expect(find.text('My Appointments'), findsOneWidget);
    expect(find.text('BOOKED'), findsOneWidget);
    expect(find.textContaining('unlocks after CONFIRMED'), findsOneWidget);
  });

  testWidgets('Doctor Profile opens from doctor card with stats and schedule dates',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      CareBookApp(repository: CareBookRepository(config: ApiConfig(forceDemoMode: true))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('login-submit-button')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Dr. Ananya Sharma'));
    await tester.pumpAndSettle();

    expect(find.text('Doctor Profile'), findsOneWidget);
    expect(find.text('Patients'), findsOneWidget);
    expect(find.text('Years Exp.'), findsOneWidget);
    expect(find.text('About Doctor'), findsOneWidget);
    expect(find.byKey(const Key('profile-book-cta')), findsOneWidget);
  });

  testWidgets('Patient registration via Register tab creates account and logs in',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      CareBookApp(repository: CareBookRepository(config: ApiConfig(forceDemoMode: true))),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('signup-name-input')), 'Ritu Sen');
    await tester.enterText(find.byKey(const Key('signup-phone-input')), '9876543210');
    await tester.enterText(find.byKey(const Key('login-email-input')), 'ritu@carebook.com');
    await tester.enterText(find.byKey(const Key('login-password-input')), 'CareBook@123');
    await tester.enterText(find.byKey(const Key('signup-confirm-input')), 'CareBook@123');

    await tester.ensureVisible(find.byKey(const Key('login-submit-button')));
    await tester.tap(find.byKey(const Key('login-submit-button')));
    await tester.pumpAndSettle();

    expect(find.text('Showing 1–10 of 200 (Page 1 / 20)'), findsOneWidget);
    expect(find.textContaining('Ritu Sen'), findsOneWidget);
  });

  testWidgets('Continue with Google signs in patient cleanly', (WidgetTester tester) async {
    await tester.pumpWidget(
      CareBookApp(repository: CareBookRepository(config: ApiConfig(forceDemoMode: true))),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('google-signin-btn')));
    await tester.tap(find.byKey(const Key('google-signin-btn')));
    await tester.pumpAndSettle();

    expect(find.text('Sign in with Google'), findsOneWidget);
    await tester.tap(find.byKey(const Key('google-confirm-btn')));
    await tester.pumpAndSettle();

    expect(find.text('Showing 1–10 of 200 (Page 1 / 20)'), findsOneWidget);
    expect(find.textContaining('Aayush Prasad'), findsOneWidget);
  });

  testWidgets('Doctor Dashboard confirms BOOKED appointment, unlocks Rx, and completes',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      CareBookApp(repository: CareBookRepository(config: ApiConfig(forceDemoMode: true))),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Doctor'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('login-submit-button')));
    await tester.pumpAndSettle();

    expect(find.text('Doctor Dashboard'), findsOneWidget);
    expect(find.text('CB-100001'), findsOneWidget);
    expect(find.textContaining('unlocks after CONFIRMED'), findsOneWidget);

    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(find.text('CONFIRMED'), findsOneWidget);
    expect(find.text('Upload Rx (PDF/JPG)'), findsOneWidget);
    expect(find.text('Mark Completed'), findsOneWidget);

    await tester.tap(find.text('Mark Completed'));
    await tester.pumpAndSettle();

    expect(find.text('COMPLETED'), findsOneWidget);
  });

  test('DemoCareBookApi enforces 5 traps cleanly', () async {
    final demo = DemoCareBookApi();
    final pat1 = await demo.login(email: 'patient01@carebook.com', password: 'CareBook@123');
    final pat2 = await demo.login(email: 'patient02@carebook.com', password: 'CareBook@123');
    final doc1 = await demo.login(email: 'doctor01@carebook.com', password: 'CareBook@123');
    final tomorrow = DateTime.now().add(const Duration(days: 1)).toIso8601String().substring(0, 10);

    // Past date blocked
    expect(
      () => demo.createAppointment(
        session: pat1,
        doctorId: 'doc-001',
        date: '2020-01-01',
        slot: '09:00 AM',
        reason: 'Old date',
        idempotencyKey: 'k-past',
      ),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 400)),
    );

    // Idempotent double tap returns same appointmentId
    final a1 = await demo.createAppointment(
      session: pat1,
      doctorId: 'doc-001',
      date: tomorrow,
      slot: '09:00 AM',
      reason: 'Checkup',
      idempotencyKey: 'k-1',
    );
    final a2 = await demo.createAppointment(
      session: pat1,
      doctorId: 'doc-001',
      date: tomorrow,
      slot: '09:00 AM',
      reason: 'Checkup',
      idempotencyKey: 'k-1',
    );
    expect(a2.appointmentId, a1.appointmentId);

    // Second patient gets 409 Slot Not Available
    expect(
      () => demo.createAppointment(
        session: pat2,
        doctorId: 'doc-001',
        date: tomorrow,
        slot: '09:00 AM',
        reason: 'Overlap',
        idempotencyKey: 'k-2',
      ),
      throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Slot Not Available')),
    );

    // Patient cannot confirm (403 Access Denied)
    expect(
      () => demo.updateAppointmentStatus(
        session: pat1,
        appointmentId: a1.appointmentId,
        status: 'CONFIRMED',
      ),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 403)),
    );

    // Doctor cannot jump BOOKED -> COMPLETED
    expect(
      () => demo.updateAppointmentStatus(
        session: doc1,
        appointmentId: a1.appointmentId,
        status: 'COMPLETED',
      ),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 409)),
    );

    // Confirm then reject >2MB or invalid type
    await demo.updateAppointmentStatus(
      session: doc1,
      appointmentId: a1.appointmentId,
      status: 'CONFIRMED',
    );
    expect(
      () => demo.uploadPrescription(
        session: doc1,
        appointmentId: a1.appointmentId,
        fileName: 'bad.png',
        contentType: 'image/png',
        bytes: [1, 2, 3],
      ),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 400)),
    );
  });
}
