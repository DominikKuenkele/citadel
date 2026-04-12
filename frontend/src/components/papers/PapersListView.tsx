import type { Paper } from '../../gen/papercrawler/v1/paper_pb'
import type { Weights } from '../../types/ui'
import { PaperCard } from './PaperCard'

type Props = {
    papers: Paper[]
    weights: Weights | null
    loading: boolean
    error: string | null
    emptyMessage: string
    page: number
    totalPages: number
    onFirstPage: () => void
    onPrevPage: () => void
    onNextPage: () => void
    onBookmark: (id: string) => void
    onStar: (id: string) => void
    onHide: (id: string) => void
    onRead: (id: string) => void
}

export function PapersListView({
    papers,
    weights,
    loading,
    error,
    emptyMessage,
    page,
    totalPages,
    onFirstPage,
    onPrevPage,
    onNextPage,
    onBookmark,
    onStar,
    onHide,
    onRead,
}: Props) {
    return (
        <>
            {error && <div className="mb-4 text-red-600">Error: {error}</div>}
            {loading && <div className="p-6 text-center text-slate-500 sm:p-10">Loading...</div>}

            {!loading && papers.length === 0 && (
                <div className="p-8 text-center text-slate-500 sm:p-16">{emptyMessage}</div>
            )}

            {!loading && papers.map((p) => (
                <PaperCard
                    key={p.id}
                    paper={p}
                    weights={weights}
                    onBookmark={onBookmark}
                    onStar={onStar}
                    onHide={onHide}
                    onRead={onRead}
                />
            ))}

            {totalPages > 1 && (
                <div className="mt-6 flex flex-wrap items-center justify-center gap-2">
                    <button
                        onClick={onFirstPage}
                        disabled={page === 1}
                        className="rounded-md border border-slate-300 bg-white px-3.5 py-1.5 text-sm hover:bg-slate-50 disabled:opacity-60"
                    >
                        First
                    </button>
                    <button
                        onClick={onPrevPage}
                        disabled={page === 1}
                        className="rounded-md border border-slate-300 bg-white px-3.5 py-1.5 text-sm hover:bg-slate-50 disabled:opacity-60"
                    >
                        Prev
                    </button>
                    <span className="px-3.5 py-1.5 text-sm text-slate-500">{page} / {totalPages}</span>
                    <button
                        onClick={onNextPage}
                        disabled={page === totalPages}
                        className="rounded-md border border-slate-300 bg-white px-3.5 py-1.5 text-sm hover:bg-slate-50 disabled:opacity-60"
                    >
                        Next
                    </button>
                </div>
            )}
        </>
    )
}
