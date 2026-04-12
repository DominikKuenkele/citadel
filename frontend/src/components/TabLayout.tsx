import type { ReactNode } from 'react'

type Props = {
    title: string
    subtitle?: string
    actions?: ReactNode
    children: ReactNode
}

export function TabLayout({ title, subtitle, actions, children }: Props) {
    return (
        <section className="space-y-4">
            <div className="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between sm:gap-4">
                <div>
                    <h1 className="text-2xl font-bold text-slate-900">{title}</h1>
                    {subtitle && <p className="mt-1 text-sm text-slate-600">{subtitle}</p>}
                </div>
                {actions && <div className="shrink-0 self-start">{actions}</div>}
            </div>
            {children}
        </section>
    )
}
