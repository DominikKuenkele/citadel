import { useState } from 'react';
import { useAuth } from 'react-oidc-context';
import { NavLink } from 'react-router-dom';
import logo from '../assets/logo.png';
import type { FeedTab } from '../types/ui';

type Props = {
}

const LIST_TABS: Array<{ id: FeedTab; label: string }> = [
    { id: 'feed', label: 'Feed' },
    { id: 'bookmarks', label: 'Bookmarks' },
    { id: 'starred', label: 'Starred' },
]

const WORKSPACE_TABS: Array<{ id: FeedTab; label: string }> = [
    { id: 'clusters', label: 'Clusters' },
    { id: 'status', label: 'Status' },
    { id: 'settings', label: 'Settings' },
]

export function AppHeader({ }: Props) {
    const [mobileOpen, setMobileOpen] = useState(false)
    const { signoutRedirect } = useAuth();

    return (
        <header className="border-b border-slate-200 bg-white px-3 py-2 sm:px-6 sm:py-3">
            <div className="mx-auto max-w-4xl flex items-center gap-x-2 px-6">
                <NavLink to="/feed">
                    <img src={logo} alt="Citadel" className="h-20 w-auto shrink-0 rounded-lg" />
                </NavLink>

                <nav className="hidden md:flex md:flex-1 md:items-center md:justify-center md:gap-1">
                    {LIST_TABS.map((t) => (
                        <NavLink
                            key={t.id}
                            to={`/${t.id}`}
                            className={({ isActive }) => [
                                'rounded-md px-3 py-1.5 text-sm font-medium transition-colors no-underline hover:no-underline',
                                isActive
                                    ? 'bg-slate-900 text-white'
                                    : 'text-slate-700 hover:bg-slate-100',
                            ].join(' ')}
                        >
                            {t.label}
                        </NavLink>
                    ))}

                    <span className="mx-2 h-5 w-px bg-slate-300" aria-hidden="true" />
                    {WORKSPACE_TABS.map((t) => (
                        <NavLink
                            key={t.id}
                            to={`/${t.id}`}
                            className={({ isActive }) => [
                                'rounded-md px-3 py-1.5 text-sm font-medium transition-colors no-underline hover:no-underline',
                                isActive
                                    ? 'bg-slate-700 text-white'
                                    : 'text-slate-700 hover:bg-slate-100',
                            ].join(' ')}
                        >
                            {t.label}
                        </NavLink>
                    ))}
                </nav>

                <div className="ml-auto flex shrink-0 items-center gap-2">
                    <button
                        type="button"
                        onClick={() => signoutRedirect()}
                        className="hidden md:block rounded-md bg-blue-600 px-3 py-1.5 text-sm text-white hover:bg-blue-700"
                    >
                        Logout
                    </button>
                    <button
                        type="button"
                        onClick={() => setMobileOpen((v) => !v)}
                        className="inline-flex h-9 w-9 items-center justify-center rounded-md border border-slate-300 bg-white text-slate-700 md:hidden"
                        aria-label={mobileOpen ? 'Close navigation menu' : 'Open navigation menu'}
                        aria-expanded={mobileOpen}
                        aria-controls="mobile-nav"
                    >
                        <svg viewBox="0 0 20 20" className="h-5 w-5" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
                            {mobileOpen ? (
                                <path d="M5 5l10 10M15 5L5 15" />
                            ) : (
                                <path d="M3 5h14M3 10h14M3 15h14" />
                            )}
                        </svg>
                    </button>
                </div>
            </div>

            {mobileOpen && (
                <div className="fixed inset-0 z-50 md:hidden" aria-hidden="false">
                    <button
                        type="button"
                        className="absolute inset-0 bg-slate-900/35"
                        onClick={() => setMobileOpen(false)}
                        aria-label="Close navigation menu"
                    />
                    <nav
                        id="mobile-nav"
                        className="absolute right-0 top-0 h-full w-[280px] max-w-[85vw] overflow-y-auto border-l border-slate-200 bg-white p-4 shadow-2xl"
                    >
                        <div className="mb-4 flex items-center justify-between">
                            <span className="text-sm font-semibold text-slate-900">Navigation</span>
                            <button
                                type="button"
                                onClick={() => setMobileOpen(false)}
                                className="rounded-md p-1.5 text-slate-500 hover:bg-slate-100 hover:text-slate-700"
                                aria-label="Close navigation menu"
                            >
                                <svg viewBox="0 0 20 20" className="h-5 w-5" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
                                    <path d="M5 5l10 10M15 5L5 15" />
                                </svg>
                            </button>
                        </div>

                        <div className="mb-3">
                            <div className="mb-1 px-1 text-[11px] font-semibold uppercase tracking-[0.08em] text-slate-500">Lists</div>
                            {LIST_TABS.map((t) => (
                                <NavLink
                                    key={t.id}
                                    to={`/${t.id}`}
                                    onClick={() => setMobileOpen(false)}
                                    className={({ isActive }) => [
                                        'mb-1 block w-full rounded-md px-3 py-2 text-sm font-medium transition-colors no-underline hover:no-underline last:mb-0',
                                        isActive ? 'bg-slate-900 text-white' : 'text-slate-700 hover:bg-slate-100',
                                    ].join(' ')}
                                >
                                    {t.label}
                                </NavLink>
                            ))}
                        </div>

                        <div>
                            <div className="mb-1 px-1 text-[11px] font-semibold uppercase tracking-[0.08em] text-slate-500">Workspace</div>
                            {WORKSPACE_TABS.map((t) => (
                                <NavLink
                                    key={t.id}
                                    to={`/${t.id}`}
                                    onClick={() => setMobileOpen(false)}
                                    className={({ isActive }) => [
                                        'mb-1 block w-full rounded-md px-3 py-2 text-sm font-medium transition-colors no-underline hover:no-underline last:mb-0',
                                        isActive ? 'bg-slate-700 text-white' : 'text-slate-700 hover:bg-slate-100',
                                    ].join(' ')}
                                >
                                    {t.label}
                                </NavLink>
                            ))}
                        </div>
                    </nav>
                </div>
            )}
        </header>
    )
}
