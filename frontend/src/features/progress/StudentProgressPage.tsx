import { useParams } from 'react-router'
import { AssessmentCard } from './AssessmentCard'
import { useProgressLabels } from './labels'
import { NextAssignmentEditor } from './NextAssignmentEditor'
import { Segments, Unavailable } from './parts'
import { ProgressTabs, useProgressTab } from './ProgressTabs'
import { ayahCountOf } from './quran'
import { StaffHeader } from './StaffHeader'
import { SurahDetail } from './SurahDetail'
import { useStaffStudent, type StaffStudent } from './useStaffStudent'

/** One student's progress for the staff of a circle. Only a current teacher may add the student's other circles, and only to the map and recitations. */
export function StudentProgressPage() {
  const { t } = useProgressLabels()
  const student = useStaffStudent()
  const { tab } = useProgressTab()
  const { circleId, studentId, accessUntil, canAssess, isLost, scope } = student
  const isReadOnly = student.isFormer || accessUntil !== null
  return (
    <>
      <StudentHeader student={student} title={t('تقدم الطالب', 'Student progress')} back={student.base} />
      {isLost ? <Unavailable /> : (
        <ProgressTabs
          key={studentId}
          scope={scope}
          links={{ surah: surahLink(student) }}
          filter={!isReadOnly && <ScopeControl student={student} canChoose={canAssess && (tab === 'map' || tab === 'recitations')} />}
          aside={!isReadOnly && <NextAssignmentEditor circleId={circleId} studentId={studentId} />}
          mapHint={canAssess ? t('اختر سورة لعرضها أو لتقييم حفظها.', 'Choose a Surah to view it or assess memorization.') : undefined}
          endsWithAccess={isReadOnly}
        />
      )}
    </>
  )
}

/** One Surah of a student, where a current teacher also records a decision. */
export function StudentSurahPage() {
  const { t } = useProgressLabels()
  const student = useStaffStudent()
  const { circleId, studentId, scope } = student
  const surahId = Number(useParams().surahId)
  return (
    <>
      <StudentHeader student={student} title={t('تفاصيل السورة', 'Surah detail')} back={`${student.studentPath}?tab=map${scope.allCircles ? '&scope=all' : ''}`} />
      {student.isLost || ayahCountOf(surahId) === 0 ? <Unavailable /> : (
        <SurahDetail
          scope={scope}
          surahId={surahId}
          scopeName={scope.allCircles ? t('كل الحلقات', 'All circles') : undefined}
          links={{ surah: surahLink(student) }}
          assessment={(detail, isCurrent) => <AssessmentCard key={surahId} circleId={circleId} studentId={studentId} surahId={surahId} detail={detail} isCurrent={isCurrent} />}
        />
      )}
    </>
  )
}

const surahLink = ({ studentPath, scope }: StaffStudent) => (surahId: number) => `${studentPath}/surahs/${surahId}${scope.allCircles ? '?scope=all' : ''}`

/** Says whose progress it is and how far the reader's access goes. Once the server refuses the student, neither shows. */
function StudentHeader({ student, title, back }: { student: StaffStudent; title: string; back: string }) {
  const labels = useProgressLabels()
  const { studentName, accessUntil, isLost } = student
  if (isLost || studentName === undefined) return <StaffHeader title={title} back={back} />
  return <StaffHeader title={labels.person(studentName)} facts={[title, accessUntil && labels.readOnlyUntil(accessUntil)]} back={back} />
}

/** Names the only circle shown, or lets a teacher switch to all of them. */
function ScopeControl({ student, canChoose }: { student: StaffStudent; canChoose: boolean }) {
  const { t, name } = useProgressLabels()
  const { circleName, scope, showAllCircles } = student
  if (!canChoose) return circleName && <p className="text-sm text-muted">{t(`${name(circleName)} فقط`, `${name(circleName)} only`)}</p>
  return (
    <Segments
      name={t('نطاق العرض', 'Scope')}
      options={[['circle', t('هذه الحلقة', 'This circle')], ['all', t('كل الحلقات', 'All circles')]]}
      selected={scope.allCircles ? 'all' : 'circle'}
      onSelect={(chosen) => showAllCircles(chosen === 'all')}
    />
  )
}
