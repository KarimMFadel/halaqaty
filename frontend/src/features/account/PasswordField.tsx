import { Eye, EyeOff } from 'lucide-react'
import { useState, type ComponentProps } from 'react'
import { useLocale } from '@/i18n/locale'
import { IconButton, TextField } from '@/ui'

export function PasswordField(props: Omit<ComponentProps<typeof TextField>, 'label' | 'type' | 'dir'>) {
  const { t, isRtl } = useLocale()
  const [isHidden, setHidden] = useState(true)
  return (
    <div className="relative">
      <TextField label={t('كلمة المرور', 'Password')} name="password" type={isHidden ? 'password' : 'text'} dir="ltr" className={isRtl ? 'ps-13 text-right' : 'pe-13'} {...props} />
      {/* Beside the input, below its one-line label. */}
      <IconButton
        icon={isHidden ? Eye : EyeOff}
        label={isHidden ? t('إظهار كلمة المرور', 'Show password') : t('إخفاء كلمة المرور', 'Hide password')}
        onClick={() => setHidden(!isHidden)}
        disabled={props.disabled}
        className="absolute end-0 top-[1.625rem] text-muted"
      />
    </div>
  )
}
