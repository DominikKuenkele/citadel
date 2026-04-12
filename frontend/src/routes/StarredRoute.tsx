import { useState } from 'react'
import { PapersListView } from '../components/papers/PapersListView'
import { TabLayout } from '../components/TabLayout'
import { useStarredList } from '../hooks/useFeedList'
import { usePaperActions } from '../hooks/usePaperActions'
import { useWeights } from '../hooks/useWeights'

const PAGE_SIZE = 20

export function StarredRoute() {
    const { weights } = useWeights()
    const [page, setPage] = useState(1)

    const {
        papers,
        setPapers,
        total,
        loading,
        error,
        load,
    } = useStarredList({
        page,
        pageSize: PAGE_SIZE,
    })

    const { handleBookmark, handleStar, handleHide, handleRead } = usePaperActions({
        showHidden: true,
        reloadOnUnstar: true,
        setPapers,
        load,
    })

    const totalPages = Math.ceil(total / PAGE_SIZE)

    return (
        <TabLayout
            title="Starred"
            subtitle="High-priority papers you marked for follow-up."
        >
            <PapersListView
                papers={papers}
                weights={weights}
                loading={loading}
                error={error}
                emptyMessage="No starred papers yet. Star papers using the button."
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
