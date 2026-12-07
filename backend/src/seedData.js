const SPECIALTIES = [
  'General Physician',
  'Cardiologist',
  'Dermatologist',
  'Orthopedic',
  'Pediatrician',
];

const FIRST_NAMES = [
  'Ananya', 'Rohan', 'Priya', 'Kabir', 'Meera', 'Arjun', 'Sneha', 'Vikram',
  'Neha', 'Aditya', 'Kavya', 'Siddharth', 'Riya', 'Karan', 'Pooja', 'Dev',
  'Ishita', 'Nikhil', 'Divya', 'Rahul',
];

const LAST_NAMES = [
  'Sharma', 'Mehta', 'Das', 'Singh', 'Kapoor', 'Verma', 'Nair', 'Iyer',
  'Patel', 'Reddy', 'Joshi', 'Kulkarni', 'Gupta', 'Rao', 'Malhotra',
];

const DEFAULT_SLOTS = [
  '09:00 AM',
  '10:30 AM',
  '12:00 PM',
  '02:00 PM',
  '03:30 PM',
  '05:00 PM',
];

function getInitials(name) {
  const cleaned = name.replace(/^Dr\.\s+/i, '').trim().split(/\s+/);
  return cleaned
    .slice(0, 2)
    .map((p) => p[0]?.toUpperCase() || '')
    .join('');
}

function buildDoctors(count = 200) {
  const featured = [
    {
      doctorId: 'doc-001',
      name: 'Dr. Ananya Sharma',
      specialty: 'General Physician',
      qualification: 'MBBS, MD (General Medicine)',
      experienceYears: 8,
      experienceLabel: '8 years experience',
      fee: 500,
      rating: '4.9',
      reviewsCount: 142,
      patientsCount: '320+',
      clinicName: 'CareBook City Clinic',
      clinicAddress: 'GS Road, Guwahati, Assam',
      initials: 'AS',
      bio: 'Preventive care, fever, respiratory & chronic wellness consultations.',
      active: true,
    },
    {
      doctorId: 'doc-002',
      name: 'Dr. Rohan Mehta',
      specialty: 'Cardiologist',
      qualification: 'MBBS, DM (Cardiology)',
      experienceYears: 12,
      experienceLabel: '12 years experience',
      fee: 900,
      rating: '4.8',
      reviewsCount: 198,
      patientsCount: '480+',
      clinicName: 'HeartCare Specialty Center',
      clinicAddress: 'Zoo Road, Guwahati, Assam',
      initials: 'RM',
      bio: 'Hypertension, ECG review, lipid management & heart health.',
      active: true,
    },
    {
      doctorId: 'doc-003',
      name: 'Dr. Priya Das',
      specialty: 'Dermatologist',
      qualification: 'MBBS, MD (Dermatology)',
      experienceYears: 6,
      experienceLabel: '6 years experience',
      fee: 700,
      rating: '4.9',
      reviewsCount: 115,
      patientsCount: '260+',
      clinicName: 'ClearSkin Dermatology',
      clinicAddress: 'Six Mile, Guwahati, Assam',
      initials: 'PD',
      bio: 'Clinical dermatology, allergies, acne & skin barrier care.',
      active: true,
    },
    {
      doctorId: 'doc-004',
      name: 'Dr. Kabir Singh',
      specialty: 'Orthopedic',
      qualification: 'MBBS, MS (Orthopedics)',
      experienceYears: 10,
      experienceLabel: '10 years experience',
      fee: 800,
      rating: '4.7',
      reviewsCount: 164,
      patientsCount: '390+',
      clinicName: 'OrthoPlus Joint Care',
      clinicAddress: 'Panbazar, Guwahati, Assam',
      initials: 'KS',
      bio: 'Joint pain, sports injuries, spine & fracture follow-up.',
      active: true,
    },
  ];

  const clinics = [
    'GS Road, Guwahati, Assam',
    'Zoo Road, Guwahati, Assam',
    'Six Mile, Guwahati, Assam',
    'Beltola, Guwahati, Assam',
    'Panbazar, Guwahati, Assam',
  ];
  const doctors = [...featured];
  const now = new Date().toISOString();

  for (let i = featured.length + 1; i <= count; i += 1) {
    const first = FIRST_NAMES[(i - 1) % FIRST_NAMES.length];
    const last = LAST_NAMES[Math.floor((i - 1) / 3) % LAST_NAMES.length];
    const specialty = SPECIALTIES[(i - 1) % SPECIALTIES.length];
    const expYears = 4 + ((i * 3) % 16);
    const fee = 450 + ((i % 7) * 100);
    const rating = (4.5 + ((i % 5) * 0.1)).toFixed(1);
    const name = `Dr. ${first} ${last}`;

    doctors.push({
      doctorId: `doc-${String(i).padStart(3, '0')}`,
      name,
      specialty,
      qualification: `MBBS, MD (${specialty})`,
      experienceYears: expYears,
      experienceLabel: `${expYears} years experience`,
      fee,
      rating,
      reviewsCount: 40 + ((i * 7) % 160),
      patientsCount: `${120 + ((i * 11) % 380)}+`,
      clinicName: 'CareBook Partner Clinic',
      clinicAddress: clinics[(i - 1) % clinics.length],
      initials: getInitials(name),
      bio: `Senior ${specialty} offering evidence-based video & clinic consultations.`,
      active: true,
      createdAt: now,
    });
  }

  return doctors.map((d) => ({ ...d, catalog: 'DOCTOR', createdAt: d.createdAt || now }));
}

function getFutureDates(days = 5, startDate = new Date()) {
  const dates = [];
  for (let d = 0; d < days; d += 1) {
    const dt = new Date(startDate.getTime() + d * 24 * 60 * 60 * 1000);
    dates.push(dt.toISOString().slice(0, 10));
  }
  return dates;
}

function buildSlotsForDoctors(doctors, { days = 5, doctorLimit = 25, startDate = new Date() } = {}) {
  const dates = getFutureDates(days, startDate);
  const targetDoctors = doctors.slice(0, doctorLimit);
  const slots = [];
  const now = new Date().toISOString();

  for (const doc of targetDoctors) {
    for (const date of dates) {
      for (const slot of DEFAULT_SLOTS) {
        slots.push({
          slotId: `${doc.doctorId}#${date}#${slot}`,
          doctorDate: `${doc.doctorId}#${date}`,
          doctorId: doc.doctorId,
          date,
          slot,
          availableCount: 1,
          available: true,
          booked: false,
          appointmentId: null,
          updatedAt: now,
        });
      }
    }
  }
  return slots;
}

module.exports = {
  SPECIALTIES,
  DEFAULT_SLOTS,
  buildDoctors,
  buildSlotsForDoctors,
  getFutureDates,
};
