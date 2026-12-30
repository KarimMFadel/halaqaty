// Fills the throwaway backend of tool/backend.sh with people, one public
// circle and a weekly schedule. Run it again for a second, separate set.
//   node tool/seed.mjs [name]
const api = 'http://127.0.0.1:18080/api/v1'
const identity = 'http://127.0.0.1:19099/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo'
const run = process.argv[2] ?? 'demo'
const password = 'halaqaty-local-1' // Only for the Firebase emulator.
const termsVersion = '2026-12-26'

async function request(method, url, { body, person } = {}) {
  const response = await fetch(url, {
    method,
    headers: {
      'Content-Type': 'application/json',
      ...(person && { Authorization: `Bearer ${person.token}`, 'X-Halaqaty-Session-ID': person.session }),
    },
    body: body && JSON.stringify(body),
  })
  const text = await response.text()
  if (!response.ok) throw new Error(`${method} ${url}: ${response.status} ${text}`)
  return text ? JSON.parse(text) : null
}

async function person(role, displayName, language = 'ar') {
  const email = `${role}.${run}@example.com`
  const { idToken } = await request('POST', identity, { body: { email, password, returnSecureToken: true } })
  const made = { email, token: idToken, session: '' }
  const session = await request('POST', `${api}/auth/register`, {
    person: made, body: { display_name: displayName, preferred_language: language },
  })
  Object.assign(made, { session: session.session_id, id: session.user.id })
  await request('PUT', `${api}/auth/me/terms`, { person: made, body: { version: termsVersion } })
  await request('PUT', `${api}/auth/me`, {
    person: made,
    body: { full_name: displayName, display_name: displayName, preferred_language: language, birth_date: '1995-05-05', country: 'EG', timezone: 'Africa/Cairo' },
  })
  return made
}

const people = {
  teacher: await person('teacher', 'الشيخ أحمد'),
  supervisor: await person('supervisor', 'محمود حسن'),
  student1: await person('student1', 'يوسف علي'),
  student2: await person('student2', 'عمر خالد'),
  student3: await person('student3', 'Bilal Smith', 'en'),
  outsider: await person('outsider', 'إبراهيم سعيد'),
}
const circle = await request('POST', `${api}/circles`, {
  person: people.teacher,
  body: { name: `حلقة النور ${run}`, description: 'حفظ ومراجعة بعد صلاة العشاء', rules: 'الحضور في الموعد', max_capacity: 20, is_private: false, gender_restriction: 'unspecified', language: 'ar', grading_policy: 'required', join_policy: 'open' },
})
for (const [name, role] of [['supervisor', 'teacher'], ['student1', 'student'], ['student2', 'student'], ['student3', 'student']]) {
  const invitation = await request('POST', `${api}/circles/${circle.id}/invitations`, {
    person: people.teacher, body: { recipient_user_id: people[name].id, role },
  })
  await request('POST', `${api}/circle-invitations/${invitation.id}/accept`, { person: people[name] })
}
await request('PUT', `${api}/circles/${circle.id}/members/${people.supervisor.id}/role`, {
  person: people.teacher, body: { role: 'supervisor' },
})
console.log(JSON.stringify({ password, circleId: circle.id, people: Object.fromEntries(Object.entries(people).map(([key, { email, id }]) => [key, { email, id }])) }, null, 2))
