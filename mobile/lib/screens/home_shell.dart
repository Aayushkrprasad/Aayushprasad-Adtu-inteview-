import 'package:flutter/material.dart';

import '../models/carebook_models.dart';
import '../services/carebook_api.dart';
import '../theme/carebook_theme.dart';
import 'appointments_screen.dart';
import 'book_screen.dart';
import 'doctors_screen.dart';

class HomeShell extends StatefulWidget {
  final CareBookRepository api;
  final UserSession session;
  final ValueChanged<UserSession> onSessionUpdated;
  final VoidCallback onLogout;
  final Future<void> Function() onOpenServerConfig;

  const HomeShell({
    super.key,
    required this.api,
    required this.session,
    required this.onSessionUpdated,
    required this.onLogout,
    required this.onOpenServerConfig,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tabIndex = 0;
  Doctor? _selectedDoctor;
  String? _prefillDate;
  String? _prefillSlot;
  int _appointmentsRefreshSignal = 0;
  final Map<String, PendingAttachment> _pendingAttachments = {};

  @override
  void initState() {
    super.initState();
    if (widget.session.isDoctor) {
      _tabIndex = 2;
    }
  }

  void _openBookingForDoctor(Doctor doc, {String? initialDate, String? initialSlot}) {
    setState(() {
      _selectedDoctor = doc;
      _prefillDate = initialDate;
      _prefillSlot = initialSlot;
      _tabIndex = 1;
    });
  }

  void _onAppointmentBooked(Appointment appt, PendingAttachment? attachment) {
    if (attachment != null) {
      _pendingAttachments[appt.appointmentId] = attachment;
    }
    setState(() {
      _appointmentsRefreshSignal += 1;
      _tabIndex = 2;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Booked ${appt.appointmentId} (${appt.slot})'),
        backgroundColor: CareBookColors.primary,
      ),
    );
  }

  void _openProfileSheet() {
    final nameCtrl = TextEditingController(text: widget.session.name);
    final phoneCtrl = TextEditingController(text: widget.session.phone);
    final bloodCtrl = TextEditingController(text: widget.session.bloodGroup);
    final addrCtrl = TextEditingController(text: widget.session.address);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: CareBookColors.primarySoft,
                    child: Text(
                      widget.session.isDoctor ? 'DR' : 'PT',
                      style: const TextStyle(
                        color: CareBookColors.primary,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.session.name,
                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                        Text(
                          '${widget.session.email} • ${widget.session.role.toUpperCase()}',
                          style: const TextStyle(fontSize: 12, color: CareBookColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Full Name'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                decoration: const InputDecoration(labelText: 'Phone Number'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: bloodCtrl,
                      decoration: const InputDecoration(labelText: 'Blood Group'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: addrCtrl,
                      decoration: const InputDecoration(labelText: 'Address'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: CareBookColors.primary),
                onPressed: () {
                  widget.onSessionUpdated(
                    widget.session.copyWith(
                      name: nameCtrl.text.trim().isEmpty ? widget.session.name : nameCtrl.text.trim(),
                      phone: phoneCtrl.text.trim(),
                      bloodGroup: bloodCtrl.text.trim(),
                      address: addrCtrl.text.trim(),
                    ),
                  );
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Profile updated')),
                  );
                },
                child: const Text('Save Profile'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final roleBadge = widget.session.isDoctor ? 'DR' : 'PT';
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('CareBook', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 19)),
            Text(
              '${widget.session.name} • ${widget.api.modeLabel}',
              style: const TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'API / Demo Settings',
            icon: const Icon(Icons.tune),
            onPressed: widget.onOpenServerConfig,
          ),
          GestureDetector(
            onTap: _openProfileSheet,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: CircleAvatar(
                radius: 16,
                backgroundColor: Colors.white,
                child: Text(
                  roleBadge,
                  style: const TextStyle(
                    color: CareBookColors.primary,
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: widget.onLogout,
          ),
        ],
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          DoctorsScreen(
            api: widget.api,
            onBookDoctor: _openBookingForDoctor,
          ),
          BookScreen(
            api: widget.api,
            session: widget.session,
            selectedDoctor: _selectedDoctor,
            initialDate: _prefillDate,
            initialSlot: _prefillSlot,
            onBooked: _onAppointmentBooked,
          ),
          AppointmentsScreen(
            api: widget.api,
            session: widget.session,
            refreshSignal: _appointmentsRefreshSignal,
            pendingAttachments: _pendingAttachments,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        indicatorColor: CareBookColors.primarySoft,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.medical_information_outlined),
            selectedIcon: Icon(Icons.medical_information, color: CareBookColors.primary),
            label: 'Doctors',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month, color: CareBookColors.primary),
            label: 'Book',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long, color: CareBookColors.primary),
            label: 'Appointments',
          ),
        ],
      ),
    );
  }
}
