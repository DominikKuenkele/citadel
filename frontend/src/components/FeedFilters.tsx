
import React from 'react'
import { useVenueSearch } from '../hooks/useVenueSearch'
import type { Cluster } from '../types/ui'

type Props = {
    q: string
    onQueryChange: (q: string) => void
    peerOnly: boolean
    onPeerOnlyChange: (next: boolean) => void
    showHidden: boolean
    onShowHiddenChange: (next: boolean) => void
    clusters: Cluster[]
    clusterId: string | undefined
    onClusterChange: (id: string | undefined) => void
    sortBy: string
    onSortByChange: (next: string) => void
    sortDir: string
    onSortDirChange: (next: string) => void
    dateFrom: Date | undefined
    onDateFromChange: (next: Date | undefined) => void
    dateTo: Date | undefined
    onDateToChange: (next: Date | undefined) => void
    venues: string[]
    onVenuesChange: (next: string[]) => void
    authors: string[]
    onAuthorsChange: (next: string[]) => void
}

const SORT_OPTIONS = [
    { value: 'relevancy', label: 'Relevancy' },
    { value: 'published_date', label: 'Publish date' },
    { value: 'citations', label: 'Citations' },
    { value: 'author_reputation', label: 'Author reputation' },
]

function toInputDate(d: Date | undefined): string {
    if (!d) return ''
    return d.toISOString().slice(0, 10)
}

function fromInputDate(s: string): Date | undefined {
    if (!s) return undefined
    const d = new Date(s)
    return isNaN(d.getTime()) ? undefined : d
}

export function FeedFilters({
    q, onQueryChange,
    peerOnly, onPeerOnlyChange,
    showHidden, onShowHiddenChange,
    clusters, clusterId, onClusterChange,
    sortBy, onSortByChange,
    sortDir, onSortDirChange,
    dateFrom, onDateFromChange,
    dateTo, onDateToChange,
    venues, onVenuesChange,
    authors, onAuthorsChange,
}: Props) {
    const [venueInput, setVenueInput] = React.useState('')
    const [venueDropdownOpen, setVenueDropdownOpen] = React.useState(false)
    const [authorInput, setAuthorInput] = React.useState('')
    const [showAdvanced, setShowAdvanced] = React.useState(false)
    const { venues: venueSuggestions } = useVenueSearch(venueInput)

    // If there are clusters, always have one selected
    React.useEffect(() => {
        if (clusters.length > 0 && (!clusterId || !clusters.some(c => c.id === clusterId))) {
            onClusterChange(clusters[0].id)
        }
    }, [clusters, clusterId, onClusterChange])

    const selectedCluster = clusterId ? clusters.find((c) => c.id === clusterId) : undefined

    function addVenue(v: string) {
        const trimmed = v.trim()
        if (trimmed && !venues.includes(trimmed)) {
            onVenuesChange([...venues, trimmed])
        }
        setVenueInput('')
        setVenueDropdownOpen(false)
    }

    function removeVenue(v: string) {
        onVenuesChange(venues.filter(x => x !== v))
    }

    function addAuthor(a: string) {
        const trimmed = a.trim()
        if (trimmed && !authors.includes(trimmed)) {
            onAuthorsChange([...authors, trimmed])
        }
        setAuthorInput('')
    }

    function removeAuthor(a: string) {
        onAuthorsChange(authors.filter(x => x !== a))
    }

    const hasActiveFilters = dateFrom || dateTo || venues.length > 0 || authors.length > 0

    return (
        <div className="mb-5">
            {clusters.length === 0 ? (
                <div className="mb-3 rounded-lg border border-slate-200 bg-white p-2.5">
                    <div className="flex flex-wrap gap-2">
                        <button
                            type="button"
                            className="rounded-full border px-3 py-1.5 text-xs font-medium transition-colors border-slate-900 bg-slate-900 text-white"
                            disabled
                        >
                            No cluster
                        </button>
                    </div>
                </div>
            ) : (
                <div className="mb-3 rounded-lg border border-slate-200 bg-white p-2.5">
                    <div className="flex flex-wrap gap-2">
                        {clusters.map((c) => (
                            <button
                                key={c.id}
                                type="button"
                                onClick={() => onClusterChange(c.id)}
                                className={[
                                    'rounded-full border px-3 py-1.5 text-xs font-medium transition-colors',
                                    clusterId === c.id
                                        ? 'border-blue-600 bg-blue-600 text-white'
                                        : 'border-slate-200 bg-white text-slate-700 hover:bg-slate-100',
                                ].join(' ')}
                            >
                                {c.name}
                            </button>
                        ))}
                    </div>

                    {selectedCluster && selectedCluster.keywords.length > 0 && (
                        <div className="mt-2.5 flex flex-wrap gap-1.5">
                            {selectedCluster.keywords.map((phrase) => (
                                <span
                                    key={phrase}
                                    className="rounded-full bg-slate-100 px-2.5 py-1 text-xs text-slate-700"
                                >
                                    {phrase}
                                </span>
                            ))}
                        </div>
                    )}
                </div>
            )}

            {/* Primary row: search + sort + toggles */}
            <div className="flex flex-col gap-3 sm:flex-row sm:flex-wrap sm:items-center">
                <input
                    value={q}
                    onChange={(e) => onQueryChange(e.target.value)}
                    placeholder="Search title, abstract, authors..."
                    className="w-full min-w-0 flex-1 rounded-md border border-slate-300 px-3 py-2 text-sm"
                />

                {/* Sort controls */}
                <div className="flex shrink-0 items-center gap-1">
                    <select
                        value={sortBy}
                        onChange={(e) => onSortByChange(e.target.value)}
                        className="rounded-md border border-slate-300 px-2 py-2 text-sm"
                    >
                        {SORT_OPTIONS.map(opt => (
                            <option key={opt.value} value={opt.value}>{opt.label}</option>
                        ))}
                    </select>
                    <button
                        type="button"
                        title={sortDir === 'desc' ? 'Descending' : 'Ascending'}
                        onClick={() => onSortDirChange(sortDir === 'desc' ? 'asc' : 'desc')}
                        className="rounded-md border border-slate-300 px-2 py-2 text-sm hover:bg-slate-100"
                    >
                        {sortDir === 'desc' ? '↓' : '↑'}
                    </button>
                </div>

                <label className="flex w-full cursor-pointer items-center gap-2 text-sm text-slate-700 sm:w-auto sm:whitespace-nowrap">
                    <input type="checkbox" checked={peerOnly} onChange={(e) => onPeerOnlyChange(e.target.checked)} />
                    Peer-reviewed only
                </label>
                <label className="flex w-full cursor-pointer items-center gap-2 text-sm text-slate-700 sm:w-auto sm:whitespace-nowrap">
                    <input type="checkbox" checked={showHidden} onChange={(e) => onShowHiddenChange(e.target.checked)} />
                    Show hidden
                </label>

                {/* Advanced filters toggle */}
                <button
                    type="button"
                    onClick={() => setShowAdvanced(v => !v)}
                    className={[
                        'flex shrink-0 items-center gap-1 rounded-md border px-2.5 py-2 text-sm transition-colors',
                        showAdvanced || hasActiveFilters
                            ? 'border-blue-600 bg-blue-50 text-blue-700'
                            : 'border-slate-300 bg-white text-slate-600 hover:bg-slate-100',
                    ].join(' ')}
                >
                    Filters{hasActiveFilters ? ` (${(dateFrom ? 1 : 0) + (dateTo ? 1 : 0) + venues.length + authors.length})` : ''}
                </button>
            </div>

            {/* Advanced filters panel */}
            {showAdvanced && (
                <div className="mt-3 rounded-lg border border-slate-200 bg-white p-3 flex flex-col gap-4">
                    {/* Date range */}
                    <div className="flex flex-wrap items-center gap-3">
                        <span className="shrink-0 text-xs font-medium text-slate-500 uppercase tracking-wide w-20">Date range</span>
                        <div className="flex items-center gap-2 flex-wrap">
                            <input
                                type="date"
                                value={toInputDate(dateFrom)}
                                onChange={(e) => onDateFromChange(fromInputDate(e.target.value))}
                                className="rounded-md border border-slate-300 px-2 py-1.5 text-sm"
                            />
                            <span className="text-slate-400 text-sm">–</span>
                            <input
                                type="date"
                                value={toInputDate(dateTo)}
                                onChange={(e) => onDateToChange(fromInputDate(e.target.value))}
                                className="rounded-md border border-slate-300 px-2 py-1.5 text-sm"
                            />
                            {(dateFrom || dateTo) && (
                                <button
                                    type="button"
                                    onClick={() => { onDateFromChange(undefined); onDateToChange(undefined) }}
                                    className="text-xs text-slate-400 hover:text-slate-700"
                                >
                                    Clear
                                </button>
                            )}
                        </div>
                    </div>

                    {/* Venues */}
                    <div className="flex flex-wrap items-start gap-3">
                        <span className="shrink-0 text-xs font-medium text-slate-500 uppercase tracking-wide w-20 pt-1.5">Venues</span>
                        <div className="flex flex-1 flex-col gap-2 min-w-0">
                            <div className="relative flex gap-2">
                                <div className="relative flex-1">
                                    <input
                                        value={venueInput}
                                        onChange={(e) => {
                                            setVenueInput(e.target.value)
                                            setVenueDropdownOpen(true)
                                        }}
                                        onFocus={() => setVenueDropdownOpen(true)}
                                        onBlur={() => setTimeout(() => setVenueDropdownOpen(false), 150)}
                                        onKeyDown={(e) => {
                                            if (e.key === 'Enter' || e.key === ',') { e.preventDefault(); addVenue(venueInput) }
                                            if (e.key === 'Escape') setVenueDropdownOpen(false)
                                        }}
                                        placeholder="Search venues…"
                                        className="w-full rounded-md border border-slate-300 px-2 py-1.5 text-sm"
                                    />
                                    {venueDropdownOpen && venueSuggestions.length > 0 && (
                                        <ul className="absolute z-20 mt-1 max-h-48 w-full overflow-y-auto rounded-md border border-slate-200 bg-white shadow-lg">
                                            {venueSuggestions
                                                .filter(v => !venues.includes(v))
                                                .map(v => (
                                                    <li key={v}>
                                                        <button
                                                            type="button"
                                                            onMouseDown={(e) => { e.preventDefault(); addVenue(v) }}
                                                            className="w-full px-3 py-2 text-left text-sm hover:bg-slate-100 truncate"
                                                        >
                                                            {v}
                                                        </button>
                                                    </li>
                                                ))}
                                        </ul>
                                    )}
                                </div>
                                <button
                                    type="button"
                                    onClick={() => addVenue(venueInput)}
                                    className="rounded-md border border-slate-300 px-3 py-1.5 text-sm hover:bg-slate-100"
                                >
                                    Add
                                </button>
                            </div>
                            {venues.length > 0 && (
                                <div className="flex flex-wrap gap-1.5">
                                    {venues.map(v => (
                                        <span key={v} className="flex items-center gap-1 rounded-full bg-blue-100 px-2.5 py-1 text-xs text-blue-800">
                                            {v}
                                            <button type="button" onClick={() => removeVenue(v)} className="hover:text-blue-600">×</button>
                                        </span>
                                    ))}
                                </div>
                            )}
                        </div>
                    </div>

                    {/* Authors */}
                    <div className="flex flex-wrap items-start gap-3">
                        <span className="shrink-0 text-xs font-medium text-slate-500 uppercase tracking-wide w-20 pt-1.5">Authors</span>
                        <div className="flex flex-1 flex-col gap-2 min-w-0">
                            <div className="flex gap-2">
                                <input
                                    value={authorInput}
                                    onChange={(e) => setAuthorInput(e.target.value)}
                                    onKeyDown={(e) => {
                                        if (e.key === 'Enter' || e.key === ',') { e.preventDefault(); addAuthor(authorInput) }
                                    }}
                                    placeholder="Add author name (Enter to add)…"
                                    className="flex-1 rounded-md border border-slate-300 px-2 py-1.5 text-sm"
                                />
                                <button
                                    type="button"
                                    onClick={() => addAuthor(authorInput)}
                                    className="rounded-md border border-slate-300 px-3 py-1.5 text-sm hover:bg-slate-100"
                                >
                                    Add
                                </button>
                            </div>
                            {authors.length > 0 && (
                                <div className="flex flex-wrap gap-1.5">
                                    {authors.map(a => (
                                        <span key={a} className="flex items-center gap-1 rounded-full bg-violet-100 px-2.5 py-1 text-xs text-violet-800">
                                            {a}
                                            <button type="button" onClick={() => removeAuthor(a)} className="hover:text-violet-600">×</button>
                                        </span>
                                    ))}
                                </div>
                            )}
                        </div>
                    </div>
                </div>
            )}
        </div>
    )
}
