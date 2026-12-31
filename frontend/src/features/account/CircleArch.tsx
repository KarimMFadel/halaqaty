import { cx } from '@/ui'
import './account.css'

const seats = [0, 45, 90, 135, 180, 225, 270, 315]

/** A circle under the arch of the logo, with the turn moving from seat to seat. Decorative. */
export function CircleArch({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 600 760" preserveAspectRatio="xMidYMin slice" aria-hidden className={cx('overflow-visible', className)}>
      <defs>
        <linearGradient id="dawn" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#e9b96f" />
          <stop offset=".6" stopColor="#f8ecd2" />
        </linearGradient>
        <path id="arch" d="M300 0C272 84 20 104 20 340V1400H580V340C580 104 328 84 300 0Z" />
      </defs>
      <use href="#arch" fill="#0c6248" />
      <use href="#arch" fill="#06452f" transform="translate(36 52) scale(.88)" />
      <use href="#arch" fill="#147454" transform="translate(48 64) scale(.84)" />
      <use href="#arch" fill="url(#dawn)" transform="translate(78 108) scale(.74)" />
      <circle cx="300" cy="440" r="142" fill="none" stroke="#c9a566" strokeWidth="3" />
      {seats.map((angle) => (
        <circle key={angle} className="seat" cx="300" cy="298" r="33" transform={`rotate(${angle} 300 440)`} />
      ))}
      <circle className="turn" cx="300" cy="298" r="33" />
      <image href={`${import.meta.env.BASE_URL}logo.svg`} x="240" y="380" width="120" height="120" />
    </svg>
  )
}
