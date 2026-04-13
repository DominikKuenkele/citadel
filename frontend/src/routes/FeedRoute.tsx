import { FeedFilters } from '../components/FeedFilters'
import { PapersListView } from '../components/papers/PapersListView'
import { TabLayout } from '../components/TabLayout'
import { useClusters } from '../hooks/useClusters'
import { useDebouncedValue } from '../hooks/useDebouncedValue'
import { useFeedList } from '../hooks/useFeedList'
import { useFeedQueryState } from '../hooks/useFeedQueryState'
import { usePaperActions } from '../hooks/usePaperActions'
import { useWeights } from '../hooks/useWeights'

const PAGE_SIZE = 20

export function FeedRoute() {
    const { weights } = useWeights()
    const { clusters } = useClusters()
    const { q, setQ, peerOnly, setPeerOnly, showHidden, setShowHidden, page, setPage, clusterId, setClusterId, sortBy, setSortBy, sortDir, setSortDir, dateFrom, setDateFrom, dateTo, setDateTo, venues, setVenues, authors, setAuthors } = useFeedQueryState()
    const debouncedQ = useDebouncedValue(q, 350)

    const {
        papers,
        setPapers,
        total,
        loading,
        error,
        load,
    } = useFeedList({
        page,
        pageSize: PAGE_SIZE,
        q: debouncedQ,
        peerOnly,
        showHidden,
        clusterId,
        sortBy,
        sortDir,
        dateFrom,
        dateTo,
        venues,
        authors,
    })

    const { handleBookmark, handleStar, handleHide, handleRead } = usePaperActions({
        showHidden,
        reloadOnUnstar: false,
        setPapers,
        load,
    })

    const totalPages = Math.ceil(total / PAGE_SIZE)

    return (
        <TabLayout
            title="Feed"
            subtitle="Browse and rank papers with query, quality filters, and optional topic cluster scoring."
        >
            <FeedFilters
                q={q}
                onQueryChange={(next) => {
                    setQ(next)
                    setPage(1)
                }}
                peerOnly={peerOnly}
                onPeerOnlyChange={(next) => {
                    setPeerOnly(next)
                    setPage(1)
                }}
                showHidden={showHidden}
                onShowHiddenChange={(next) => {
                    setShowHidden(next)
                    setPage(1)
                }}
                clusters={clusters}
                clusterId={clusterId}
                onClusterChange={(next) => {
                    setClusterId(next)
                    setPage(1)
                }}
                sortBy={sortBy}
                onSortByChange={(next) => {
                    setSortBy(next)
                    setPage(1)
                }}
                sortDir={sortDir}
                onSortDirChange={(next) => {
                    setSortDir(next)
                    setPage(1)
                }}
                dateFrom={dateFrom}
                onDateFromChange={(next) => {
                    setDateFrom(next)
                    setPage(1)
                }}
                dateTo={dateTo}
                onDateToChange={(next) => {
                    setDateTo(next)
                    setPage(1)
                }}
                venues={venues}
                onVenuesChange={(next) => {
                    setVenues(next)
                    setPage(1)
                }}
                authors={authors}
                onAuthorsChange={(next) => {
                    setAuthors(next)
                    setPage(1)
                }}
            />

            <PapersListView
                papers={papers}
                weights={weights}
                loading={loading}
                error={error}
                emptyMessage={'No papers found. Click "Crawl now" to fetch the latest papers.'}
                page={page}
                totalPages={totalPages}
                onFirstPage={() => setPage(1)}
                onPrevPage={() => setPage((curr) => Math.max(1, curr - 1))}
                onNextPage={() => setPage((curr) => Math.min(totalPages, curr + 1))}
                onBookmark={handleBookmark}
                onStar={handleStar}
                onHide={handleHide}
                onRead={handleRead}
            />
        </TabLayout>
    )
}
