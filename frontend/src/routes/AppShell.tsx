import { Outlet } from 'react-router-dom'
import { AppHeader } from '../components/AppHeader'

export function AppShell() {
    return (
        <div className="min-h-screen bg-slate-100 text-slate-900 antialiased">
            <AppHeader />

            <main className="mx-auto max-w-4xl px-3 py-4 sm:px-6 sm:py-6">
                <Outlet />
            </main>
        </div>
    )
}
