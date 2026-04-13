import { useEffect, useMemo, useState } from 'react'
import type { ACLCollectionStatus } from '../gen/papercrawler/v1/crawl_pb'
import type { Paper } from '../gen/papercrawler/v1/paper_pb'
import { useStatusData } from '../hooks/useStatusData'

type Props = {
    showHeader?: boolean
}

function sourceFromPaper(p: Paper): string {
    if (p.arxivId) return 'arXiv'
    if (p.id.startsWith('acl:')) return 'ACL'
    if (p.doi) return 'DOI'
    return 'Other'
}

function stateFromPaper(p: Paper): string {
    if (p.enrichedAt) return 'done'
    if (p.enrichError) return 'failed_enrich'
    if (p.embedError) return 'failed_embed'
    return 'pending_enrich'
}

function statusLabel(state: string): string {
    switch (state) {
        case 'pending_enrich': return 'Pending Enrich'
        case 'pending_embed': return 'Pending Embed'
        case 'failed_embed': return 'Failed Embed'
        case 'failed_enrich': return 'Failed Enrich'
        case 'done': return 'Done'
        default: return state
    }
}

function stateClass(state: string): string {
    switch (state) {
        case 'pending_enrich': return 'bg-blue-500'
        case 'pending_embed': return 'bg-sky-600'
        case 'failed_embed': return 'bg-orange-700'
        case 'failed_enrich': return 'bg-red-900'
        case 'done': return 'bg-emerald-800'
        default: return 'bg-slate-500'
    }
}

function reasonFromPaper(p: Paper): string {
    if (p.enrichError && p.enrichError.trim().length > 0) return p.enrichError
    if (p.embedError && p.embedError.trim().length > 0) return p.embedError
    return '-'
}

function NonDoneTable({ rows }: { rows: Paper[] | null }) {
    if (rows === null) return <div className="py-2 text-sm text-slate-500">Loading...</div>
    if (rows.length === 0) return <div className="py-2 text-sm text-slate-500">All papers are done.</div>

    const reasonClass = (reason: string) => {
        if (reason === '-') return 'text-slate-500'
        if (reason.toLowerCase().includes('error') || reason.toLowerCase().includes('failed')) return 'text-red-900'
        return 'text-slate-700'
    }

    return (
        <div className="mb-2 overflow-x-auto">
            <table className="w-full border-collapse text-sm">
                <thead>
                    <tr className="border-b-2 border-slate-200">
                        <th className="w-[34%] px-3 py-2 text-left font-semibold text-slate-500">Paper</th>
                        <th className="px-3 py-2 text-left font-semibold text-slate-500">Status</th>
                        <th className="px-3 py-2 text-left font-semibold text-slate-500">Source</th>
                        <th className="px-3 py-2 text-left font-semibold text-slate-500">Error</th>
                    </tr>
                </thead>
                <tbody>
                    {rows.map((row) => {
                        const reason = reasonFromPaper(row)
                        return (
                            <tr key={row.id} className="border-b border-slate-100">
                                <td className="max-w-[280px] truncate px-3 py-2" title={row.title}>{row.title}</td>
                                <td className="px-3 py-2">
                                    <span className={`rounded-full px-2 py-1 text-xs font-semibold text-white ${stateClass(stateFromPaper(row))}`}>
                                        {statusLabel(stateFromPaper(row))}
                                    </span>
                                </td>
                                <td className="px-3 py-2 text-slate-500">{sourceFromPaper(row)}</td>
                                <td className={`px-3 py-2 ${reasonClass(reason)}`}>{reason}</td>
                            </tr>
                        )
                    })}
                </tbody>
            </table>
        </div>
    )
}

function statusChip(active: boolean, label: string, activeClass: string) {
    return (
        <span className={`rounded-full px-2 py-0.5 text-[11px] font-semibold ${active ? `${activeClass} text-white` : 'bg-slate-200 text-slate-600'}`}>
            {label}
        </span>
    )
}

function ACLCollectionsTable({
    rows,
    reloadingCollectionId,
    onReloadNow,
}: {
    rows: ACLCollectionStatus[]
    reloadingCollectionId: string | null
    onReloadNow: (collectionId: string) => Promise<void>
}) {
    const [page, setPage] = useState(1)
    const [pageSize, setPageSize] = useState(50)

    useEffect(() => {
        setPage(1)
    }, [rows.length])

    const total = rows.length
    const totalPages = Math.max(1, Math.ceil(total / pageSize))
    const currentPage = Math.min(page, totalPages)
    const start = (currentPage - 1) * pageSize
    const end = Math.min(start + pageSize, total)
    const pageRows = useMemo(() => rows.slice(start, end), [rows, start, end])
    const hasPrevPage = currentPage > 1
    const hasNextPage = currentPage < totalPages

    if (rows.length === 0) return <div className="py-2 text-sm text-slate-500">No ACL collections available.</div>

    return (
        <>
            <div className="mb-2 flex items-center justify-between text-xs text-slate-500">
                <span>
                    Showing {total === 0 ? 0 : start + 1}-{end} of {total.toLocaleString()}
                </span>
                <div className="flex items-center gap-2">
                    <label htmlFor="acl-page-size" className="text-xs text-slate-500">Page size</label>
                    <select
                        id="acl-page-size"
                        value={pageSize}
                        onChange={(e) => {
                            setPageSize(Number(e.target.value))
                            setPage(1)
                        }}
                        className="rounded-md border border-slate-300 bg-white px-2 py-1 text-xs"
                    >
                        <option value={25}>25</option>
                        <option value={50}>50</option>
                        <option value={100}>100</option>
                    </select>
                </div>
            </div>
            <div className="overflow-x-auto">
                <table className="w-full border-collapse text-sm">
                    <thead>
                        <tr className="border-b-2 border-slate-200">
                            <th className="px-3 py-2 text-left font-semibold text-slate-500">Collection</th>
                            <th className="px-3 py-2 text-left font-semibold text-slate-500">Venue</th>
                            <th className="px-3 py-2 text-left font-semibold text-slate-500">Year</th>
                            <th className="px-3 py-2 text-left font-semibold text-slate-500">Papers</th>
                            <th className="px-3 py-2 text-left font-semibold text-slate-500">Flags</th>
                            <th className="px-3 py-2 text-right font-semibold text-slate-500">Action</th>
                        </tr>
                    </thead>
                    <tbody>
                        {pageRows.map((row) => {
                            const reloading = reloadingCollectionId === row.id
                            return (
                                <tr key={row.id} className="border-b border-slate-100">
                                    <td className="px-3 py-2 font-mono text-xs text-slate-700">{row.id}</td>
                                    <td className="px-3 py-2 text-slate-700">{row.venueDisplay || row.venueSlug}</td>
                                    <td className="px-3 py-2 text-slate-600">{row.year}</td>
                                    <td className="px-3 py-2 text-slate-600">{row.paperCount.toLocaleString()}</td>
                                    <td className="px-3 py-2">
                                        <div className="flex flex-wrap items-center gap-2">
                                            {statusChip(row.loaded, 'Loaded', 'bg-emerald-700')}
                                            {statusChip(row.changed, 'Changed', 'bg-blue-700')}
                                        </div>
                                    </td>
                                    <td className="px-3 py-2 text-right">
                                        <button
                                            onClick={() => {
                                                void onReloadNow(row.id)
                                            }}
                                            disabled={reloading}
                                            className="rounded-md border border-slate-300 bg-white px-2.5 py-1 text-xs hover:bg-slate-50 disabled:cursor-not-allowed disabled:opacity-40"
                                        >
                                            {reloading ? 'Reloading...' : 'Reload Now'}
                                        </button>
                                    </td>
                                </tr>
                            )
                        })}
                    </tbody>
                </table>
            </div>
            <div className="mt-3 flex items-center justify-end gap-2">
                <button
                    onClick={() => setPage((p) => Math.max(1, p - 1))}
                    disabled={!hasPrevPage}
                    className="rounded-md border border-slate-300 bg-white px-3 py-1.5 text-sm disabled:cursor-not-allowed disabled:opacity-40"
                >
                    Previous
                </button>
                <span className="text-xs text-slate-500">
                    Page {currentPage} of {totalPages}
                </span>
                <button
                    onClick={() => setPage((p) => Math.min(totalPages, p + 1))}
                    disabled={!hasNextPage}
                    className="rounded-md border border-slate-300 bg-white px-3 py-1.5 text-sm disabled:cursor-not-allowed disabled:opacity-40"
                >
                    Next
                </button>
            </div>
        </>
    )
}

export function StatusPanel({ showHeader = true }: Props) {
    const {
        stats,
        error,
        loading,
        loadingNotDone,
        loadingACLCollections,
        showNotDone,
        notDone,
        notDoneTotal,
        notDonePage,
        notDonePageSize,
        aclCollections,
        aclSourceRevision,
        aclCollectionsError,
        reloadingCollectionId,
        hasPrevNotDonePage,
        hasNextNotDonePage,
        stateCounts,
        reload,
        reloadACLCollection,
        toggleNotDone,
        nextNotDonePage,
        prevNotDonePage,
    } = useStatusData()

    if (loading) return <div className="p-16 text-center text-slate-500">Loading...</div>
    if (error) return <div className="p-6 text-red-600">Error: {error}</div>
    if (!stats) return null

    const sectionHead = (title: string) => <div className="my-7 text-xs font-bold uppercase tracking-wider text-slate-500">{title}</div>

    const statRow = (label: string, value: string) => (
        <div className="flex justify-between border-b border-slate-100 py-2 text-sm">
            <span className="text-slate-700">{label}</span>
            <span className="font-semibold text-slate-900">{value}</span>
        </div>
    )

    const total = Number(stats.totalPapers)
    const preferredOrder = ['pending_enrich', 'pending_embed', 'failed_embed', 'failed_enrich', 'done']
    const orderedStates = [
        ...preferredOrder.filter((s) => stateCounts[s] !== undefined),
        ...Object.keys(stateCounts).filter((s) => !preferredOrder.includes(s)).sort((a, b) => a.localeCompare(b)),
    ]
    const stateEntries = orderedStates.map((state) => ({ state, count: stateCounts[state] ?? 0 }))
    const inProgressFailed = stateEntries.filter((entry) => entry.state !== 'done').reduce((sum, entry) => sum + entry.count, 0)
    const aclHasRows = aclCollections.length > 0
    const showACLLoading = loadingACLCollections && aclHasRows

    return (
        <div className="w-full">
            <div className="flex items-center justify-between">
                {showHeader ? <h2 className="text-2xl font-bold">Pipeline Status</h2> : <span />}
                <button onClick={reload} className="rounded-md border border-slate-300 bg-white px-4 py-1.5 text-sm hover:bg-slate-50">Refresh</button>
            </div>

            {sectionHead('Corpus')}
            <div className="grid grid-cols-1 gap-8 md:grid-cols-2">
                <div>
                    {statRow('Total papers', Number(stats.totalPapers).toLocaleString())}
                    {statRow('Peer-reviewed', Number(stats.peerReviewed).toLocaleString())}
                    {statRow('Preprints', Number(stats.preprints).toLocaleString())}
                    {statRow('Bookmarked', Number(stats.bookmarked).toLocaleString())}
                    {statRow('Starred', Number(stats.starred).toLocaleString())}
                    {statRow('Hidden', Number(stats.hidden).toLocaleString())}
                </div>

                <div>
                    <div className="mb-2 text-sm text-slate-500">Pipeline state distribution</div>
                    <div className="flex h-3 overflow-hidden rounded-full bg-slate-200">
                        {stateEntries.map((entry) => {
                            const widthPct = total > 0 ? (entry.count / total) * 100 : 0
                            return <div key={entry.state} title={`${statusLabel(entry.state)}: ${entry.count} (${widthPct.toFixed(1)}%)`} className={`${stateClass(entry.state)} transition-all`} style={{ width: `${widthPct}%`, minWidth: entry.count > 0 ? 2 : 0 }} />
                        })}
                    </div>

                    <div className="mt-4 mb-1 flex items-center justify-between text-sm text-slate-500">
                        <span>Embeddings</span>
                        <span className="text-xs">{Number(stats.embedded).toLocaleString()} / {total.toLocaleString()}</span>
                    </div>
                    <div className="flex h-3 overflow-hidden rounded-full bg-slate-200">
                        <div
                            title={`Embedded: ${Number(stats.embedded).toLocaleString()} (${total > 0 ? ((Number(stats.embedded) / total) * 100).toFixed(1) : 0}%)`}
                            className="bg-violet-600 transition-all"
                            style={{ width: total > 0 ? `${(Number(stats.embedded) / total) * 100}%` : '0%' }}
                        />
                    </div>

                    <div className="mt-3 grid grid-cols-1 gap-2 sm:grid-cols-2">
                        {stateEntries.length === 0 && <div className="text-xs text-slate-500">State distribution unavailable.</div>}
                        {stateEntries.map((entry) => {
                            const pct = total > 0 ? (entry.count / total) * 100 : 0
                            return (
                                <div key={entry.state} className="flex items-center justify-between text-xs">
                                    <span className="inline-flex items-center gap-2 text-slate-700">
                                        <span className={`inline-block h-2.5 w-2.5 rounded-full ${stateClass(entry.state)}`} />
                                        {statusLabel(entry.state)}
                                    </span>
                                    <span className="text-slate-500">{entry.count.toLocaleString()} ({pct.toFixed(1)}%)</span>
                                </div>
                            )
                        })}
                    </div>

                    <div className="mt-3 rounded-md bg-amber-100 px-3 py-2 text-sm text-amber-800">
                        {inProgressFailed.toLocaleString()} in progress / failed paper{inProgressFailed !== 1 ? 's' : ''}
                    </div>
                </div>
            </div>

            {sectionHead('ACL Collections')}
            <div className="mb-2 flex items-center justify-between text-xs text-slate-500">
                <span>{aclCollections.length.toLocaleString()} collections</span>
                <span>{aclSourceRevision ? `Source revision: ${aclSourceRevision.slice(0, 12)}` : 'Source revision unavailable'}</span>
            </div>
            {showACLLoading && <div className="py-2 text-sm text-slate-500">Loading ACL collection status...</div>}
            {aclCollectionsError && <div className="py-2 text-sm text-red-600">{aclCollectionsError}</div>}
            {!aclCollectionsError && (
                <ACLCollectionsTable
                    rows={aclCollections}
                    reloadingCollectionId={reloadingCollectionId}
                    onReloadNow={reloadACLCollection}
                />
            )}

            {sectionHead('Not Done Papers')}
            <button onClick={toggleNotDone} className="mb-2 flex w-full items-center justify-between rounded-md bg-amber-100 px-3 py-2 text-left text-sm text-amber-800">
                <span>{showNotDone ? 'Hide not-done papers' : 'Load not-done papers'}</span>
                <span>{showNotDone ? '▲' : '▼'}</span>
            </button>
            {showNotDone && (
                loadingNotDone ? (
                    <div className="py-2 text-sm text-slate-500">Loading...</div>
                ) : (
                    <>
                        <div className="mb-2 flex items-center justify-between text-xs text-slate-500">
                            <span>Showing {notDone.length.toLocaleString()} of {notDoneTotal.toLocaleString()} not-done papers</span>
                            <span>Page {notDonePage.toLocaleString()} · Size {notDonePageSize.toLocaleString()}</span>
                        </div>
                        <NonDoneTable rows={notDone} />
                        <div className="mt-3 flex items-center justify-end gap-2">
                            <button
                                onClick={prevNotDonePage}
                                disabled={!hasPrevNotDonePage}
                                className="rounded-md border border-slate-300 bg-white px-3 py-1.5 text-sm disabled:cursor-not-allowed disabled:opacity-40"
                            >
                                Previous
                            </button>
                            <button
                                onClick={nextNotDonePage}
                                disabled={!hasNextNotDonePage}
                                className="rounded-md border border-slate-300 bg-white px-3 py-1.5 text-sm disabled:cursor-not-allowed disabled:opacity-40"
                            >
                                Next
                            </button>
                        </div>
                    </>
                )
            )}
        </div>
    )
}
