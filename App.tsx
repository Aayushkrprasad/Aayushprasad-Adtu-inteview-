import React, { useMemo, useState } from 'react';
import { SafeAreaView, View, Text, TextInput, Pressable, ScrollView, StyleSheet, Alert } from 'react-native';
import { StatusBar } from 'expo-status-bar';

type Role = 'patient' | 'doctor';
type Doctor = { id: string; name: string; specialty: string; experience: string; fee: number; rating: string; initials: string; slots: string[] };
type Appointment = { id: string; doctorId: string; doctor: string; specialty: string; date: string; slot: string; reason: string; status: string; fee: number };

const DOCTORS: Doctor[] = [
  { id: 'd1', name: 'Dr. Ananya Sharma', specialty: 'General Physician', experience: '8 years experience', fee: 500, rating: '4.9', initials: 'AS', slots: ['09:00 AM', '10:30 AM', '12:00 PM', '04:00 PM'] },
  { id: 'd2', name: 'Dr. Rohan Mehta', specialty: 'Cardiologist', experience: '12 years experience', fee: 900, rating: '4.8', initials: 'RM', slots: ['10:00 AM', '11:30 AM', '03:00 PM'] },
  { id: 'd3', name: 'Dr. Priya Das', specialty: 'Dermatologist', experience: '6 years experience', fee: 700, rating: '4.9', initials: 'PD', slots: ['09:30 AM', '01:00 PM', '05:00 PM'] },
  { id: 'd4', name: 'Dr. Kabir Singh', specialty: 'Orthopedic', experience: '10 years experience', fee: 800, rating: '4.7', initials: 'KS', slots: ['11:00 AM', '02:00 PM', '04:30 PM'] }
];

export default function App() {
  const [tab, setTab] = useState<'doctors' | 'book' | 'appointments'>('doctors');
  const [role, setRole] = useState<Role>('patient');
  const [query, setQuery] = useState('');
  const [selected, setSelected] = useState<Doctor>(DOCTORS[0]);
  const [date, setDate] = useState('2026-12-08');
  const [slot, setSlot] = useState('');
  const [reason, setReason] = useState('');
  const [appointments, setAppointments] = useState<Appointment[]>([]);
  const filtered = useMemo(() => DOCTORS.filter(d => `${d.name} ${d.specialty}`.toLowerCase().includes(query.toLowerCase())), [query]);

  function openBooking(d: Doctor) {
    setSelected(d); setSlot(''); setTab('book');
  }
  function bookAppointment() {
    if (!slot) return Alert.alert('Choose a slot', 'Please select an available appointment time.');
    if (!reason.trim()) return Alert.alert('Reason required', 'Please briefly describe the reason for your visit.');
    const appt: Appointment = {
      id: `CB-${Date.now().toString().slice(-6)}`, doctorId: selected.id,
      doctor: selected.name, specialty: selected.specialty, date, slot,
      reason: reason.trim(), status: 'BOOKED', fee: selected.fee
    };
    setAppointments(old => [appt, ...old]);
    setReason(''); setSlot(''); setTab('appointments');
    Alert.alert('Request submitted', 'Your appointment is booked in demo mode.');
    // TODO: POST /appointments with an idempotency key. Backend must atomically reserve the slot.
  }
  function changeStatus(id: string, status: string) {
    setAppointments(old => old.map(a => a.id === id ? { ...a, status } : a));
    // TODO: PATCH /appointments/{id}/status; enforce role, ownership and transition on backend.
  }

  return <SafeAreaView style={s.safe}>
    <StatusBar style="dark" />
    <View style={s.header}>
      <View style={s.headerRow}>
        <View><Text style={s.brand}>CareBook ✚</Text><Text style={s.sub}>Healthcare, made simpler</Text></View>
        <View style={s.avatar}><Text style={s.avatarText}>{role === 'patient' ? 'PT' : 'DR'}</Text></View>
      </View>
      <View style={s.roleRow}>
        <Text style={s.roleLabel}>PREVIEW AS</Text>
        {(['patient', 'doctor'] as Role[]).map(r => <Pressable key={r} onPress={() => setRole(r)} style={[s.rolePill, role === r && s.roleActive]}><Text style={[s.roleText, role === r && s.roleTextActive]}>{r}</Text></Pressable>)}
      </View>
    </View>

    {tab === 'doctors' && <ScrollView contentContainerStyle={s.content}>
      <Text style={s.heading}>Find your doctor</Text><Text style={s.muted}>Book appointments with trusted specialists</Text>
      <TextInput value={query} onChangeText={setQuery} placeholder="Search doctor or specialty..." style={s.search} />
      <View style={s.rowBetween}><Text style={s.section}>Available doctors</Text><Text style={s.muted}>{filtered.length} specialists</Text></View>
      {filtered.map(d => <View key={d.id} style={s.doctorCard}>
        <View style={s.doctorTop}>
          <View style={s.doctorAvatar}><Text style={s.initials}>{d.initials}</Text></View>
          <View style={{ flex: 1 }}><Text style={s.doctorName}>{d.name}</Text><Text style={s.specialty}>{d.specialty}</Text><Text style={s.muted}>{d.experience}</Text></View>
          <Text style={s.rating}>★ {d.rating}</Text>
        </View>
        <View style={s.cardBottom}><View><Text style={s.fee}>₹{d.fee}</Text><Text style={s.muted}>Consultation</Text></View><Pressable style={s.primarySmall} onPress={() => openBooking(d)}><Text style={s.primaryText}>Book now</Text></Pressable></View>
        <Text style={s.available}>● {d.slots.length} slots available today</Text>
      </View>)}
    </ScrollView>}

    {tab === 'book' && <ScrollView contentContainerStyle={s.content}>
      <Text style={s.heading}>Book appointment</Text><Text style={s.muted}>Choose a date and available time slot</Text>
      <View style={s.selectedDoctor}><View style={s.doctorAvatar}><Text style={s.initials}>{selected.initials}</Text></View><View style={{ flex: 1 }}><Text style={s.doctorName}>{selected.name}</Text><Text style={s.specialty}>{selected.specialty}</Text></View><Text style={s.fee}>₹{selected.fee}</Text></View>
      <Text style={s.section}>Appointment date</Text>
      <TextInput value={date} onChangeText={setDate} placeholder="YYYY-MM-DD" style={s.search} />
      <Text style={s.section}>Available time slots</Text>
      <View style={s.slotGrid}>{selected.slots.map(t => <Pressable key={t} onPress={() => setSlot(t)} style={[s.slot, slot === t && s.slotActive]}><Text style={[s.slotText, slot === t && s.slotTextActive]}>{t}</Text></Pressable>)}</View>
      <Text style={s.section}>Reason for visit</Text>
      <TextInput value={reason} onChangeText={setReason} placeholder="Briefly describe your concern..." multiline style={[s.search, s.reason]} />
      <Pressable style={s.primary} onPress={bookAppointment}><Text style={s.primaryText}>Confirm appointment · ₹{selected.fee}</Text></Pressable>
      <Text style={s.note}>Demo booking only. Connect AWS API before real use.</Text>
    </ScrollView>}

    {tab === 'appointments' && <ScrollView contentContainerStyle={s.content}>
      <Text style={s.heading}>{role === 'patient' ? 'My appointments' : 'Doctor dashboard'}</Text><Text style={s.muted}>{role === 'patient' ? 'Keep track of your visits' : 'Review and manage appointment requests'}</Text>
      {!appointments.length && <View style={s.empty}><Text style={s.emptyIcon}>🗓️</Text><Text style={s.section}>No appointments yet</Text><Text style={s.muted}>Your bookings will appear here.</Text></View>}
      {appointments.map(a => <View key={a.id} style={s.apptCard}>
        <View style={s.rowBetween}><Text style={s.apptId}>{a.id}</Text><Text style={s.status}>{a.status}</Text></View>
        <Text style={s.doctorName}>{a.doctor}</Text><Text style={s.specialty}>{a.specialty}</Text>
        <View style={s.detailRow}><Text style={s.muted}>📅 {a.date}</Text><Text style={s.muted}>◷ {a.slot}</Text></View>
        <Text style={s.reasonText}>Reason: {a.reason}</Text><Text style={s.fee}>₹{a.fee}</Text>
        {role === 'doctor' && a.status === 'BOOKED' && <View style={s.actionRow}><Pressable style={s.primarySmall} onPress={() => changeStatus(a.id, 'CONFIRMED')}><Text style={s.primaryText}>Confirm</Text></Pressable><Pressable style={s.cancelBtn} onPress={() => changeStatus(a.id, 'CANCELLED')}><Text style={s.cancelText}>Cancel</Text></Pressable></View>}
        {role === 'doctor' && a.status === 'CONFIRMED' && <Pressable style={s.secondary} onPress={() => changeStatus(a.id, 'COMPLETED')}><Text style={s.secondaryText}>Mark completed</Text></Pressable>}
        {role === 'patient' && ['BOOKED', 'CONFIRMED'].includes(a.status) && <Pressable style={s.cancelBtn} onPress={() => changeStatus(a.id, 'CANCELLED')}><Text style={s.cancelText}>Cancel appointment</Text></Pressable>}
      </View>)}
    </ScrollView>}

    <View style={s.nav}>
      {(['doctors', 'book', 'appointments'] as const).map(t => <Pressable key={t} onPress={() => setTab(t)} style={s.navItem}><Text style={[s.navText, tab === t && s.navSelected]}>{t === 'doctors' ? '⌕  Doctors' : t === 'book' ? '＋  Book' : '▤  Appointments'}</Text></Pressable>)}
    </View>
  </SafeAreaView>;
}

const s = StyleSheet.create({
  safe: { flex: 1, backgroundColor: '#F5F8F7' },
  header: { backgroundColor: '#FFFFFF', paddingHorizontal: 20, paddingTop: 12, paddingBottom: 14, borderBottomWidth: 1, borderColor: '#E5ECE9' },
  headerRow: { flexDirection: 'row', justifyContent: 'space-between', alignItems: 'center' },
  brand: { color: '#087E75', fontSize: 25, fontWeight: '900' },
  sub: { color: '#7B8985', fontSize: 12, marginTop: 2 },
  avatar: { width: 42, height: 42, borderRadius: 22, backgroundColor: '#E3F3F0', alignItems: 'center', justifyContent: 'center' },
  avatarText: { color: '#087E75', fontWeight: '900' },
  roleRow: { flexDirection: 'row', alignItems: 'center', gap: 8, marginTop: 13 },
  roleLabel: { color: '#82908B', fontSize: 10, fontWeight: '800', marginRight: 5 },
  rolePill: { borderWidth: 1, borderColor: '#DCE6E2', borderRadius: 20, paddingHorizontal: 14, paddingVertical: 6 },
  roleActive: { backgroundColor: '#087E75', borderColor: '#087E75' },
  roleText: { color: '#62716C', fontSize: 11, textTransform: 'capitalize' },
  roleTextActive: { color: '#FFFFFF', fontWeight: '800' },
  content: { padding: 18, paddingBottom: 32 },
  heading: { color: '#1A2D2A', fontSize: 25, fontWeight: '900' },
  muted: { color: '#81908A', fontSize: 12, marginTop: 4 },
  search: { backgroundColor: '#FFFFFF', borderWidth: 1, borderColor: '#E2EAE6', borderRadius: 13, padding: 14, marginTop: 16, marginBottom: 18, color: '#23332F' },
  rowBetween: { flexDirection: 'row', justifyContent: 'space-between', alignItems: 'center', marginBottom: 12 },
  section: { color: '#20332E', fontSize: 16, fontWeight: '900', marginTop: 13, marginBottom: 10 },
  doctorCard: { backgroundColor: '#FFFFFF', borderRadius: 16, padding: 15, borderWidth: 1, borderColor: '#E6ECE8', marginBottom: 12 },
  doctorTop: { flexDirection: 'row', alignItems: 'center', gap: 11 },
  doctorAvatar: { width: 48, height: 48, borderRadius: 15, backgroundColor: '#E2F3EF', alignItems: 'center', justifyContent: 'center' },
  initials: { color: '#087E75', fontWeight: '900', fontSize: 16 },
  doctorName: { color: '#1D302B', fontWeight: '900', fontSize: 14 },
  specialty: { color: '#087E75', fontWeight: '700', fontSize: 12, marginTop: 3 },
  rating: { color: '#B7791F', fontWeight: '900', fontSize: 12 },
  cardBottom: { flexDirection: 'row', justifyContent: 'space-between', alignItems: 'center', borderTopWidth: 1, borderColor: '#EEF2EF', marginTop: 14, paddingTop: 12 },
  fee: { color: '#087E75', fontSize: 17, fontWeight: '900', marginTop: 5 },
  primarySmall: { backgroundColor: '#087E75', borderRadius: 10, paddingHorizontal: 17, paddingVertical: 10 },
  primaryText: { color: '#FFFFFF', fontWeight: '900', fontSize: 12 },
  available: { color: '#29966E', fontSize: 11, marginTop: 12, fontWeight: '700' },
  selectedDoctor: { backgroundColor: '#FFFFFF', borderRadius: 15, padding: 13, flexDirection: 'row', alignItems: 'center', gap: 10, marginTop: 18, borderWidth: 1, borderColor: '#E6ECE8' },
  slotGrid: { flexDirection: 'row', flexWrap: 'wrap', gap: 9, marginBottom: 12 },
  slot: { borderWidth: 1, borderColor: '#DCE7E2', backgroundColor: '#FFFFFF', borderRadius: 10, padding: 11 },
  slotActive: { backgroundColor: '#087E75', borderColor: '#087E75' },
  slotText: { color: '#53645E', fontSize: 12, fontWeight: '700' },
  slotTextActive: { color: '#FFFFFF' },
  reason: { height: 90, textAlignVertical: 'top' },
  primary: { backgroundColor: '#087E75', padding: 16, borderRadius: 13, alignItems: 'center', marginTop: 4 },
  note: { color: '#8A9691', fontSize: 11, textAlign: 'center', marginTop: 12 },
  empty: { alignItems: 'center', paddingVertical: 60 },
  emptyIcon: { fontSize: 42, marginBottom: 12 },
  apptCard: { backgroundColor: '#FFFFFF', borderRadius: 15, padding: 15, marginTop: 12, borderWidth: 1, borderColor: '#E6ECE8' },
  apptId: { color: '#7E8D87', fontSize: 11, fontWeight: '800' },
  status: { color: '#087E75', backgroundColor: '#E3F3F0', paddingHorizontal: 9, paddingVertical: 5, borderRadius: 8, fontSize: 10, fontWeight: '900' },
  detailRow: { flexDirection: 'row', gap: 20, marginTop: 12 },
  reasonText: { color: '#56655F', fontSize: 12, marginTop: 12 },
  actionRow: { flexDirection: 'row', gap: 10, marginTop: 13 },
  cancelBtn: { borderWidth: 1, borderColor: '#D97777', borderRadius: 10, padding: 10, alignItems: 'center', marginTop: 12 },
  cancelText: { color: '#B94C4C', fontWeight: '800', fontSize: 12 },
  secondary: { borderWidth: 1, borderColor: '#087E75', borderRadius: 10, padding: 11, alignItems: 'center', marginTop: 12 },
  secondaryText: { color: '#087E75', fontWeight: '800', fontSize: 12 },
  nav: { flexDirection: 'row', backgroundColor: '#FFFFFF', borderTopWidth: 1, borderColor: '#E5ECE9', paddingVertical: 13 },
  navItem: { flex: 1, alignItems: 'center' },
  navText: { color: '#87938E', fontSize: 11, fontWeight: '800' },
  navSelected: { color: '#087E75' }
});
