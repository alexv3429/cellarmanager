import { useLanguage } from "../i18n/useLanguage"

export function Quantity({ amount, setAmount, max, disabled }: {
  amount: string; setAmount: (n: string) => void; max: number; disabled?: boolean
}) {
  const { t } = useLanguage()
  return <label className="movement-quantity">{t("Quantity")}
    <input type="number" inputMode="numeric" min={1} max={max} step={1} required value={amount} disabled={disabled}
      onFocus={e => e.currentTarget.select()} onChange={event => setAmount(event.target.value)} />
    <small>{t("of {count}", { count: String(max) })}</small>
  </label>
}
