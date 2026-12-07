import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/carebook_models.dart';
import '../services/carebook_api.dart';
import '../services/document_picker.dart';
import '../theme/carebook_theme.dart';

class AppointmentsScreen extends StatefulWidget {
  final CareBookRepository api;
  final UserSession session;
  final int refreshSignal;
  final Map<String, PendingAttachment> pendingAttachments;

  const AppointmentsScreen({
    super.key,
    required this.api,
    required this.session,
    required this.refreshSignal,
    required this.pendingAttachments,
  });

  @override
  State<AppointmentsScreen> createState() => _AppointmentsScreenState();
}

class _AppointmentsScreenState extends State<AppointmentsScreen> {
  String _filter = 'all';
  int _pageIndex = 0;
  final List<String?> _tokenHistory = [null];
  List<Appointment> _items = [];
  String? _nextToken;
  bool _loading = true;
  String? _error;
  String? _busyAppointmentId;

  @override
  void initState() {
    super.initState();
    _load(resetHistory: true);
  }

  @override
  void didUpdateWidget(covariant AppointmentsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshSignal != widget.refreshSignal ||
        oldWidget.session.userId != widget.session.userId) {
      _load(resetHistory: true);
    }
  }

  Future<void> _load({bool resetHistory = false}) async {
    if (resetHistory) {
      _pageIndex = 0;
      _tokenHistory
        ..clear()
        ..add(null);
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final result = await widget.api.listAppointments(
        session: widget.session,
        filter: _filter,
        limit: 10,
        nextToken: _tokenHistory[_pageIndex],
      );
      if (!mounted) return;
      setState(() {
        _items = result.items;
        _nextToken = result.nextToken;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? CareBookColors.cancelledRed : CareBookColors.primary,
      ),
    );
  }

  Future<void> _changeStatus(Appointment appt, String nextStatus) async {
    setState(() => _busyAppointmentId = appt.appointmentId);
    try {
      final updated = await widget.api.updateAppointmentStatus(
        session: widget.session,
        appointmentId: appt.appointmentId,
        status: nextStatus,
      );
      if (!mounted) return;
      setState(() {
        _items = _items.map((a) => a.appointmentId == updated.appointmentId ? updated : a).toList();
      });
      _showSnack('Status updated to $nextStatus');
    } catch (e) {
      if (!mounted) return;
      _showSnack(e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busyAppointmentId = null);
    }
  }

  Future<void> _uploadPrescription(Appointment appt) async {
    if (!appt.canAccessPrescription) {
      _showSnack('Upload is only allowed after appointment is CONFIRMED', isError: true);
      return;
    }

    final queued = widget.pendingAttachments[appt.appointmentId];
    PendingAttachment? doc = queued;
    if (doc == null) {
      final (picked, errorMsg) = await pickValidatedDocument();
      if (!mounted) return;
      if (errorMsg != null) {
        _showSnack(errorMsg, isError: true);
        return;
      }
      if (picked == null) return;
      doc = picked;
    }

    setState(() => _busyAppointmentId = appt.appointmentId);
    try {
      await widget.api.uploadPrescription(
        session: widget.session,
        appointmentId: appt.appointmentId,
        fileName: doc.fileName,
        contentType: doc.contentType,
        bytes: doc.bytes,
      );
      widget.pendingAttachments.remove(appt.appointmentId);
      await _load();
      if (!mounted) return;
      _showSnack('Uploaded ${doc.fileName} to S3');
    } catch (e) {
      if (!mounted) return;
      _showSnack(e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busyAppointmentId = null);
    }
  }

  Future<void> _viewPrescription(Appointment appt) async {
    setState(() => _busyAppointmentId = appt.appointmentId);
    try {
      final dl = await widget.api.getPrescription(
        session: widget.session,
        appointmentId: appt.appointmentId,
      );
      if (!mounted) return;
      if (dl.downloadUrl.startsWith('demo://')) {
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Prescription / Document (Demo)'),
            content: Text(
              'File: ${dl.fileName}\nType: ${dl.contentType}\nSize: ${(dl.sizeBytes / 1024).toStringAsFixed(1)} KB\n\nIn Live AWS mode, this opens the S3 pre-signed download URL.',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ],
          ),
        );
        return;
      }
      final uri = Uri.parse(dl.downloadUrl);
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        _showSnack('Could not open download link: ${dl.downloadUrl}', isError: true);
      }
    } catch (e) {
      if (!mounted) return;
      _showSnack(e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busyAppointmentId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDoctor = widget.session.isDoctor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isDoctor ? 'Doctor Dashboard' : 'My Appointments',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: CareBookColors.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final (key, label) in const [
                    ('all', 'All'),
                    ('upcoming', 'Upcoming'),
                    ('past', 'Past'),
                  ]) ...[
                    ChoiceChip(
                      label: Text(label),
                      selected: _filter == key,
                      selectedColor: CareBookColors.primary,
                      backgroundColor: Colors.white,
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: _filter == key ? Colors.white : CareBookColors.textPrimary,
                      ),
                      onSelected: (_) {
                        setState(() => _filter = key);
                        _load(resetHistory: true);
                      },
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 10),
                            OutlinedButton(
                              onPressed: () => _load(),
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _items.isEmpty
                      ? const Center(
                          child: Text(
                            'No appointments found.',
                            style: TextStyle(color: CareBookColors.textMuted),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: () => _load(),
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                            itemCount: _items.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 12),
                            itemBuilder: (_, idx) {
                              final appt = _items[idx];
                              final busy = _busyAppointmentId == appt.appointmentId;
                              final hasQueued =
                                  widget.pendingAttachments.containsKey(appt.appointmentId);

                              return Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: CareBookColors.border),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          appt.appointmentId,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12,
                                            color: CareBookColors.textMuted,
                                          ),
                                        ),
                                        _StatusBadge(status: appt.status),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      isDoctor ? appt.patientName : appt.doctorName,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w900,
                                        color: CareBookColors.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      isDoctor
                                          ? '${appt.doctorName} • ₹${appt.fee}'
                                          : '${appt.specialty} • ₹${appt.fee}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: CareBookColors.textMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        const Icon(Icons.calendar_today_outlined,
                                            size: 14, color: CareBookColors.textMuted),
                                        const SizedBox(width: 4),
                                        Text(appt.date, style: const TextStyle(fontSize: 12)),
                                        const SizedBox(width: 14),
                                        const Icon(Icons.access_time,
                                            size: 14, color: CareBookColors.textMuted),
                                        const SizedBox(width: 4),
                                        Text(appt.slot, style: const TextStyle(fontSize: 12)),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Reason: ${appt.reason}',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    const SizedBox(height: 12),
                                    _StatusTimeline(status: appt.status),
                                    const SizedBox(height: 12),
                                    if (!appt.canAccessPrescription)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: CareBookColors.scaffold,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: const Row(
                                          children: [
                                            Icon(Icons.lock_outline,
                                                size: 14, color: CareBookColors.textMuted),
                                            SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                'Prescription / ID Proof unlocks after CONFIRMED',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: CareBookColors.textMuted,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        if (isDoctor && appt.status == 'BOOKED') ...[
                                          FilledButton(
                                            style: FilledButton.styleFrom(
                                              backgroundColor: CareBookColors.confirmedGreen,
                                            ),
                                            onPressed: busy
                                                ? null
                                                : () => _changeStatus(appt, 'CONFIRMED'),
                                            child: const Text('Confirm'),
                                          ),
                                          OutlinedButton(
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: CareBookColors.cancelledRed,
                                            ),
                                            onPressed: busy
                                                ? null
                                                : () => _changeStatus(appt, 'CANCELLED'),
                                            child: const Text('Cancel'),
                                          ),
                                        ],
                                        if (isDoctor && appt.status == 'CONFIRMED') ...[
                                          FilledButton(
                                            style: FilledButton.styleFrom(
                                              backgroundColor: CareBookColors.primary,
                                            ),
                                            onPressed: busy
                                                ? null
                                                : () => _changeStatus(appt, 'COMPLETED'),
                                            child: const Text('Mark Completed'),
                                          ),
                                          OutlinedButton(
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: CareBookColors.cancelledRed,
                                            ),
                                            onPressed: busy
                                                ? null
                                                : () => _changeStatus(appt, 'CANCELLED'),
                                            child: const Text('Cancel'),
                                          ),
                                        ],
                                        if (!isDoctor &&
                                            (appt.status == 'BOOKED' ||
                                                appt.status == 'CONFIRMED'))
                                          OutlinedButton(
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: CareBookColors.cancelledRed,
                                            ),
                                            onPressed: busy
                                                ? null
                                                : () => _changeStatus(appt, 'CANCELLED'),
                                            child: const Text('Cancel'),
                                          ),
                                        if (appt.canAccessPrescription) ...[
                                          OutlinedButton.icon(
                                            onPressed: busy ? null : () => _uploadPrescription(appt),
                                            icon: const Icon(Icons.upload_file, size: 16),
                                            label: Text(
                                              hasQueued
                                                  ? 'Upload Queued File'
                                                  : (isDoctor
                                                      ? 'Upload Rx (PDF/JPG)'
                                                      : 'Upload Proof (≤2MB)'),
                                            ),
                                          ),
                                          if (appt.hasUploadedFile)
                                            FilledButton.icon(
                                              style: FilledButton.styleFrom(
                                                backgroundColor: CareBookColors.primary,
                                              ),
                                              onPressed: busy ? null : () => _viewPrescription(appt),
                                              icon: const Icon(Icons.description_outlined, size: 16),
                                              label: const Text('View Prescription'),
                                            ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
        ),
        if (_pageIndex > 0 || _nextToken != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: CareBookColors.border)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                OutlinedButton(
                  onPressed: _pageIndex > 0 && !_loading
                      ? () {
                          _pageIndex -= 1;
                          _load();
                        }
                      : null,
                  child: const Text('Prev'),
                ),
                Text('Page ${_pageIndex + 1}',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: CareBookColors.primary),
                  onPressed: _nextToken != null && !_loading
                      ? () {
                          if (_tokenHistory.length <= _pageIndex + 1) {
                            _tokenHistory.add(_nextToken);
                          }
                          _pageIndex += 1;
                          _load();
                        }
                      : null,
                  child: const Text('Next'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String status;

  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (status) {
      'CONFIRMED' => (CareBookColors.confirmedSoft, CareBookColors.confirmedGreen),
      'COMPLETED' => (CareBookColors.completedSoft, CareBookColors.completedIndigo),
      'CANCELLED' => (CareBookColors.cancelledSoft, CareBookColors.cancelledRed),
      _ => (CareBookColors.bookedSoft, CareBookColors.bookedBlue),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Text(
        status,
        style: TextStyle(color: fg, fontSize: 10, fontWeight: FontWeight.w900),
      ),
    );
  }
}

class _StatusTimeline extends StatelessWidget {
  final String status;

  const _StatusTimeline({required this.status});

  @override
  Widget build(BuildContext context) {
    if (status == 'CANCELLED') {
      return const Row(
        children: [
          _StepDot(label: 'Booked', active: true, color: CareBookColors.bookedBlue),
          Expanded(child: Divider(color: CareBookColors.cancelledRed, thickness: 2)),
          _StepDot(label: 'Cancelled', active: true, color: CareBookColors.cancelledRed),
        ],
      );
    }

    final confirmedDone = status == 'CONFIRMED' || status == 'COMPLETED';
    final completedDone = status == 'COMPLETED';

    return Row(
      children: [
        const _StepDot(label: 'Booked', active: true, color: CareBookColors.confirmedGreen),
        Expanded(
          child: Divider(
            color: confirmedDone ? CareBookColors.confirmedGreen : CareBookColors.border,
            thickness: 2,
          ),
        ),
        _StepDot(
          label: 'Confirmed',
          active: confirmedDone,
          color: CareBookColors.confirmedGreen,
        ),
        Expanded(
          child: Divider(
            color: completedDone ? CareBookColors.completedIndigo : CareBookColors.border,
            thickness: 2,
          ),
        ),
        _StepDot(
          label: 'Completed',
          active: completedDone,
          color: CareBookColors.completedIndigo,
        ),
      ],
    );
  }
}

class _StepDot extends StatelessWidget {
  final String label;
  final bool active;
  final Color color;

  const _StepDot({required this.label, required this.active, required this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? color : Colors.white,
            border: Border.all(color: active ? color : CareBookColors.border, width: 2),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: active ? FontWeight.w800 : FontWeight.w500,
            color: active ? CareBookColors.textPrimary : CareBookColors.textMuted,
          ),
        ),
      ],
    );
  }
}
