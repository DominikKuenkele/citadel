import { useRef, useState } from 'react'
import { usePapersApi } from '../../api'
import { VenueTierLabel, type Paper } from '../../gen/papercrawler/v1/paper_pb'
import { DEFAULT_WEIGHTS, type Weights } from '../../types/ui'
import { tsToDate } from '../../utils/date'

function clamp01(v: number): number {
    if (!Number.isFinite(v)) return 0
    if (v < 0) return 0
    if (v > 1) return 1
    return v
}

function tierMeta(label: VenueTierLabel): { label: string; className: string } {
    switch (label) {
        case VenueTierLabel.TIER_1:
            return { label: 'Tier 1', className: 'bg-emerald-600' }
        case VenueTierLabel.TIER_2:
            return { label: 'Tier 2', className: 'bg-blue-600' }
        case VenueTierLabel.WORKSHOP:
            return { label: 'Workshop', className: 'bg-violet-600' }
        case VenueTierLabel.PREPRINT:
            return { label: 'Preprint', className: 'bg-slate-500' }
        default:
            return { label: 'Unknown', className: 'bg-slate-500' }
    }
}

function TierBadge({ tierLabel }: { tierLabel: VenueTierLabel }) {
    const meta = tierMeta(tierLabel)
    return <span className={`mr-2 rounded px-2 py-0.5 text-xs font-semibold text-white ${meta.className}`}>{meta.label}</span>
}

function ScoreBreakdown({ paper, weights }: { paper: Paper; weights: Weights | null }) {
    const w = weights ?? DEFAULT_WEIGHTS
    const [open, setOpen] = useState(false)

    const dims = [
        { key: 'recency', label: 'Recency', score: clamp01(paper.scoreRecency), weight: clamp01(w.recency), color: '#0ea5e9' },
        { key: 'citations', label: 'Citations', score: clamp01(paper.scoreCitations), weight: clamp01(w.citations), color: '#f59e0b' },
        { key: 'keyword', label: 'Relevance', score: clamp01(paper.scoreKeyword), weight: clamp01(w.keyword), color: '#8b5cf6' },
        { key: 'venue', label: 'Venue', score: clamp01(paper.scoreVenue), weight: clamp01(w.venue), color: '#16a34a' },
        { key: 'velocity', label: 'Trending', score: clamp01(paper.scoreVelocity ?? 0), weight: clamp01(w.velocity), color: '#ef4444' },
        { key: 'author', label: 'Author rep.', score: clamp01(paper.scoreAuthor ?? 0), weight: clamp01(w.author), color: '#ec4899' },
    ]

    const total = clamp01(paper.scoreTotal)

    return (
        <div className="mt-2">
            <button onClick={() => setOpen((v) => !v)} className="w-full text-left">
                <div className="flex items-center gap-2">
                    <div className="flex h-2.5 flex-1 overflow-hidden rounded bg-slate-200">
                        {dims.map((d) => (
                            <div
                                key={d.key}
                                title={`${d.label}: ${Math.round(d.score * 100)}%`}
                                style={{ width: `${Math.max(0, d.weight * d.score * 100)}%`, background: d.color }}
                            />
                        ))}
                    </div>
                    <span className={`min-w-9 text-right text-xs font-bold ${total >= 0.6 ? 'text-emerald-600' : total >= 0.35 ? 'text-amber-600' : 'text-slate-500'}`}>
                        {(total * 100).toFixed(0)}%
                    </span>
                    <span className="text-[10px] text-slate-400">{open ? '▲' : '▼'}</span>
                </div>
            </button>
            {open && (
                <div className="mt-2 space-y-1.5 text-xs">
                    {dims.map((d) => (
                        <div key={d.key} className="grid grid-cols-[76px_1fr_40px] items-center gap-2 sm:grid-cols-[88px_1fr_44px]">
                            <span className="text-slate-500">{d.label}</span>
                            <div className="h-1.5 overflow-hidden rounded bg-slate-200">
                                <div className="h-full" style={{ width: `${d.score * 100}%`, background: d.color }} />
                            </div>
                            <span className="text-right text-slate-600">{(d.score * 100).toFixed(0)}%</span>
                        </div>
                    ))}
                </div>
            )}
        </div>
    )
}

function ActionBtn({ title, active, onClick, children }: { title: string; active: boolean; onClick: () => void; children: React.ReactNode }) {
    return (
        <button
            title={title}
            onClick={onClick}
            className={`rounded border px-2.5 py-1 text-xs ${active ? 'border-blue-200 bg-blue-50 text-blue-600' : 'border-slate-300 bg-white text-slate-500'}`}
        >
            {children}
        </button>
    )
}

type Props = {
    paper: Paper
    weights: Weights | null
    onBookmark: (id: string) => void
    onStar: (id: string) => void
    onHide: (id: string) => void
    onRead: (id: string) => void
}

export function PaperCard({ paper, onBookmark, onStar, onHide, onRead, weights }: Props) {
    const [similarOpen, setSimilarOpen] = useState(false)
    const [similar, setSimilar] = useState<Paper[]>([])
    const [loadingSimilar, setLoadingSimilar] = useState(false)
    const [abstractOpen, setAbstractOpen] = useState(false)
    const [bibtexMsg, setBibtexMsg] = useState('')
    const bibtexTimer = useRef<ReturnType<typeof setTimeout> | null>(null)
    const papersApi = usePapersApi()

    const date = (() => {
        if (!paper.publishedDate) return '-'
        const d = tsToDate(paper.publishedDate)
        if (paper.datePrecision === 'month') return d.toLocaleDateString('de-DE', { month: 'long', year: 'numeric' })
        return d.toLocaleDateString('de-DE', { day: '2-digit', month: '2-digit', year: 'numeric' })
    })()

    const authorList = paper.authors
        ? paper.authors.split(',').map((x) => x.trim()).filter(Boolean).slice(0, 4).join(', ') + (paper.authors.split(',').filter(Boolean).length > 4 ? ' et al.' : '')
        : null

    const abstractText = paper.abstract?.trim() ?? ''
    const abstractPreviewLength = 380
    const abstractNeedsToggle = abstractText.length > abstractPreviewLength
    const abstractDisplay = abstractOpen || !abstractNeedsToggle
        ? abstractText
        : `${abstractText.slice(0, abstractPreviewLength).trimEnd()}...`

    const handleBibtex = async () => {
        try {
            const res = await papersApi.getBibtex(paper.id)
            await navigator.clipboard.writeText(res.bibtex)
            setBibtexMsg('Copied!')
        } catch {
            setBibtexMsg('Error')
        }
        if (bibtexTimer.current) clearTimeout(bibtexTimer.current)
        bibtexTimer.current = setTimeout(() => setBibtexMsg(''), 2000)
    }

    const handleSimilar = async () => {
        if (similarOpen) {
            setSimilarOpen(false)
            return
        }
        setSimilarOpen(true)
        if (similar.length > 0) return
        setLoadingSimilar(true)
        try {
            const res = await papersApi.getSimilar(paper.id, 5)
            setSimilar(res.papers)
        } catch {
            setSimilar([])
        } finally {
            setLoadingSimilar(false)
        }
    }

    return (
        <div className={`mb-3 rounded-lg border border-slate-200 p-3 sm:p-4 ${paper.hidden ? 'bg-slate-50 opacity-70' : 'bg-white'}`}>
            <div className="flex flex-col gap-3">
                <div className="flex-1">
                    <div className="mb-1.5 flex flex-wrap items-center justify-between gap-2">
                        <div className="min-w-0">
                            <TierBadge tierLabel={paper.venueTierLabel} />
                            {paper.venue && <span className="text-xs text-slate-500">{paper.venue}</span>}
                        </div>
                        <div className="flex shrink-0 items-center gap-1.5">
                            <button
                                onClick={() => onStar(paper.id)}
                                title={paper.starred ? 'Unstar' : 'Star'}
                                className={`h-8 w-8 rounded-md border text-base leading-none ${paper.starred ? 'border-amber-300 bg-amber-50 text-amber-700' : 'border-slate-300 bg-white text-slate-500'}`}
                                aria-label={paper.starred ? 'Unstar' : 'Star'}
                            >
                                <svg viewBox="0 0 20 20" className="mx-auto h-4 w-4" fill="currentColor" aria-hidden="true">
                                    <path d="M10 1.5l2.63 5.33 5.88.86-4.25 4.14 1 5.86L10 15.02 4.74 17.7l1-5.86L1.5 7.69l5.88-.86L10 1.5z" />
                                </svg>
                            </button>
                            <button
                                onClick={() => onBookmark(paper.id)}
                                title={paper.bookmarked ? 'Remove bookmark' : 'Bookmark'}
                                className={`h-8 w-8 rounded-md border text-base leading-none ${paper.bookmarked ? 'border-blue-300 bg-blue-50 text-blue-700' : 'border-slate-300 bg-white text-slate-500'}`}
                                aria-label={paper.bookmarked ? 'Remove bookmark' : 'Bookmark'}
                            >
                                <svg viewBox="0 0 20 20" className="mx-auto h-4 w-4" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
                                    <path d="M5 2.5h10v15l-5-3-5 3v-15z" />
                                </svg>
                            </button>
                        </div>
                    </div>
                    <h3 className="mb-1 text-[15px] font-semibold">
                        {paper.url ? <a href={paper.url} target="_blank" rel="noopener noreferrer" className="text-blue-600 hover:underline">{paper.title}</a> : paper.title}
                    </h3>
                    <div className="mb-2 flex flex-wrap items-center gap-x-2.5 gap-y-1 text-xs text-slate-500">
                        {authorList && <span>{authorList}</span>}
                        {paper.publishedDate && <span>{date}</span>}
                        <span>{paper.citationCount} citations</span>
                        {paper.readAt && <span className="text-emerald-600">Read</span>}
                    </div>

                    {paper.abstract && (
                        <div>
                            <p className="text-sm text-slate-700">{abstractDisplay}</p>
                            {abstractNeedsToggle && (
                                <button
                                    type="button"
                                    onClick={() => setAbstractOpen((v) => !v)}
                                    className="mt-1 text-xs font-medium text-blue-600 hover:text-blue-700"
                                >
                                    {abstractOpen ? 'Show less' : 'Show more'}
                                </button>
                            )}
                        </div>
                    )}
                    <ScoreBreakdown paper={paper} weights={weights} />

                    <div className="mt-2.5 flex flex-wrap items-center gap-2">
                        <ActionBtn title={paper.readAt ? 'Mark unread' : 'Mark as read'} active={!!paper.readAt} onClick={() => onRead(paper.id)}>
                            {paper.readAt ? 'Read' : 'Mark read'}
                        </ActionBtn>
                        <ActionBtn title={paper.hidden ? 'Unhide' : 'Hide from feed'} active={paper.hidden} onClick={() => onHide(paper.id)}>
                            {paper.hidden ? 'Hidden' : 'Hide'}
                        </ActionBtn>
                        <ActionBtn title="Copy BibTeX to clipboard" active={false} onClick={handleBibtex}>
                            {bibtexMsg || 'BibTeX'}
                        </ActionBtn>
                        <ActionBtn title="Show similar papers" active={similarOpen} onClick={handleSimilar}>
                            Similar
                        </ActionBtn>
                    </div>

                    {similarOpen && (
                        <div className="mt-2.5 rounded-md border border-slate-200 bg-slate-50 p-2.5">
                            {loadingSimilar ? (
                                <span className="text-sm text-slate-500">Loading...</span>
                            ) : similar.length === 0 ? (
                                <span className="text-sm text-slate-500">No embeddings yet - run a crawl first.</span>
                            ) : (
                                similar.map((s) => (
                                    <div key={s.id} className="mb-1.5">
                                        <span className="mr-1.5 text-xs text-slate-500">{(s.scoreTotal * 100).toFixed(0)}%</span>
                                        {s.url ? <a href={s.url} target="_blank" rel="noopener noreferrer" className="text-sm text-blue-600 hover:underline">{s.title}</a> : <span className="text-sm">{s.title}</span>}
                                    </div>
                                ))
                            )}
                        </div>
                    )}
                </div>
            </div>
        </div>
    )
}
