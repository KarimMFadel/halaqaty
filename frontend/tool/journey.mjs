// Walks one whole lesson in real browsers, a teacher and two students, against
// tool/backend.sh and `npm run dev:local`: create a session, enter, speak, prepare a
// round, recite, grade, set an assignment, chat, mute, end, then read the
// attendance and the progress. Pictures go to test-results/journey.
//   node tool/journey.mjs
import { chromium } from '@playwright/test'
import { execFileSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'

const site = 'http://localhost:5173/app'
const run = `journey${Date.now()}`
const { password, circleId } = JSON.parse(execFileSync(process.execPath, [fileURLToPath(new URL('seed.mjs', import.meta.url)), run], { encoding: 'utf8' }))
const browser = await chromium.launch({ channel: 'chrome', args: ['--use-fake-device-for-media-stream', '--use-fake-ui-for-media-stream'] })
const pages = []

async function enter(who, viewport) {
  const context = await browser.newContext({ viewport, locale: 'ar-EG' })
  context.setDefaultTimeout(12_000)
  // Editing a file must not reload the page and drop the person from the room.
  await context.routeWebSocket(/token=/, (socket) => { if (!socket.url().includes('5173/app/')) socket.connectToServer() })
  await context.addInitScript(() => {
    window.peers = []
    window.RTCPeerConnection = class extends window.RTCPeerConnection { constructor(...args) { super(...args); window.peers.push(this) } }
  })
  const page = await context.newPage()
  Object.assign(page, { who, problems: [] })
  page.on('pageerror', (error) => page.problems.push(error.message))
  pages.push(page)
  await page.goto(`${site}/login`)
  await page.locator('input[type=email]').fill(`${who}.${run}@example.com`)
  await page.locator('input[type=password]').fill(password)
  await page.locator('button[type=submit]').click()
  await page.waitForURL('**/home')
  return page
}

let isFailed = false
async function step(name, action) {
  if (isFailed) return
  try {
    const found = await action()
    console.log('ok  ', name, found ?? '')
  } catch (error) {
    isFailed = true
    console.log('FAIL', name, error.message.slice(0, 500))
    for (const page of pages) await picture(page, `failed-${page.who}`)
  }
}
const picture = (page, name) => page.screenshot({ path: `test-results/journey/${name}.png` })
const button = (page, name) => page.getByRole('button', { name }).first()
const inDialog = (page, name) => page.locator('dialog[open]').getByRole('button', { name }).click()
const heardBytes = (page) => page.evaluate(async () => {
  let bytes = 0
  for (const peer of window.peers) for (const report of (await peer.getStats()).values()) if (report.type === 'inbound-rtp') bytes += report.bytesReceived
  return bytes
})
async function hears(page) {
  const before = await heardBytes(page)
  await page.waitForTimeout(1500)
  return (await heardBytes(page)) - before
}
async function openMicrophone(page) {
  await button(page, 'فتح الميكروفون').click()
  await button(page, 'أوافق وأفتح الميكروفون').click()
  await button(page, 'إغلاق الميكروفون').waitFor()
}

const phone = { width: 390, height: 844 }
const [teacher, yusuf, omar] = await Promise.all([enter('teacher', { width: 1440, height: 900 }), enter('student1', phone), enter('student2', phone)])
const students = [yusuf, omar]

await step('the teacher creates and starts a session', async () => {
  await teacher.goto(`${site}/circles/${circleId}/sessions`)
  await button(teacher, 'إنشاء جلسة').click()
  await teacher.waitForURL('**/room/**')
  await button(teacher, 'بدء الجلسة').click()
  await teacher.getByRole('toolbar').waitFor()
})
await step('the students find it and enter', async () => {
  for (const page of students) {
    await page.goto(`${site}/circles/${circleId}/sessions`)
    await page.locator('a[href*="/room/"]').first().click()
    await button(page, 'انضمام').click()
    await page.getByRole('toolbar').waitFor()
    await button(page, 'رفع اليد').click()
  }
  await picture(omar, 'student-room')
})
await step('the teacher speaks and a student hears', async () => {
  await openMicrophone(teacher)
  await yusuf.waitForTimeout(1000)
  const bytes = await hears(yusuf)
  if (bytes < 1000) throw new Error(`only ${bytes} bytes of sound`)
  return `${bytes} bytes in 1.5 s`
})
await step('the teacher prepares a graded round', async () => {
  await button(teacher, 'إعداد جولة').click()
  await teacher.locator('dialog[open]').getByLabel('التقييم مطلوب').check()
  await inDialog(teacher, 'تأكيد')
  await button(teacher, /^التالي:/).waitFor()
  await picture(teacher, 'teacher-room')
})
await step('a student recites, is graded and gets an assignment', async () => {
  await button(teacher, /^التالي:/).click()
  const isYusuf = await Promise.race(students.map((page) => page.getByText(/جاء دورك|دورك الآن/).first().waitFor({ state: 'attached' }).then(() => page === yusuf)))
  const reciter = isYusuf ? yusuf : omar
  await button(teacher, 'بدء التلاوة').click()
  await openMicrophone(reciter)
  await picture(reciter, 'student-turn')
  await button(teacher, 'إنهاء التلاوة').click()
  await teacher.getByRole('group', { name: 'التقييم' }).getByRole('button').first().click()
  await picture(teacher, 'teacher-grading')
  await button(teacher, 'حفظ التقييم').click()
  await button(teacher, 'اختيار حفظ جديد').click()
  await button(teacher, 'اختيار هذا النطاق').click()
  await picture(teacher, 'teacher-assignment')
  await button(teacher, 'حفظ الواجب').click()
  await button(teacher, /^التالي:/).waitFor()
  teacher.reciter = reciter
  return reciter.who
})
await step('muting everyone closes every microphone', async () => {
  await button(teacher, 'المزيد').click()
  await teacher.getByRole('menuitem', { name: 'كتم الجميع' }).click()
  // The server mutes every speaker, the teacher too, as in the mobile app.
  for (const page of [teacher.reciter, teacher]) await button(page, 'فتح الميكروفون').waitFor()
})
await step('a chat message reaches the room', async () => {
  await button(omar, /^المحادثة/).click()
  await omar.locator('textarea').fill('جزاكم الله خيرًا')
  await button(omar, 'إرسال').click()
  await button(teacher, /^المحادثة/).click()
  await teacher.getByText('جزاكم الله خيرًا', { exact: true }).waitFor()
  await picture(teacher, 'teacher-chat')
  await button(teacher, /^المحادثة/).click()
})
await step('the teacher ends the session for everyone', async () => {
  await button(teacher, 'مغادرة').click()
  // The last one in charge is asked once, with both choices.
  await inDialog(teacher, 'إنهاء الجلسة للجميع')
  for (const page of pages) await page.getByText('انتهت الجلسة').first().waitFor()
})
await step('the summary, attendance and progress show it', async () => {
  await teacher.getByRole('link', { name: 'ملخص الجلسة' }).click()
  await teacher.waitForTimeout(1500)
  await picture(teacher, 'teacher-summary')
  await teacher.reciter.getByRole('link', { name: 'مراجعة الحضور' }).click()
  await teacher.reciter.waitForTimeout(1500)
  await picture(teacher.reciter, 'student-attendance')
  await teacher.reciter.goto(`${site}/progress`)
  await teacher.reciter.waitForTimeout(1500)
  await picture(teacher.reciter, 'student-progress')
})
for (const page of pages) if (page.problems.length) { isFailed = true; console.log('errors of', page.who, page.problems) }
await browser.close()
process.exitCode = isFailed ? 1 : 0
