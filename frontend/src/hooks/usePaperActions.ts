import { useQueryClient } from '@tanstack/react-query'
import { useCallback } from 'react'
import { usePapersApi } from '../api'
import type { Paper } from '../gen/papercrawler/v1/paper_pb'
import { queryKeys } from './queryKeys'

type Params = {
    showHidden: boolean
    reloadOnUnbookmark?: boolean
    reloadOnUnstar?: boolean
    setPapers: React.Dispatch<React.SetStateAction<Paper[]>>
    load: () => Promise<void>
}

/** Merge only the user-state fields from a toggle response into the existing paper.
 *  Computed scores (recency, velocity, total) are not returned by toggle endpoints
 *  and must not overwrite the values already present in the list. */
function mergeToggleResult(prev: Paper, next: Paper): Paper {
    return {
        ...prev,
        bookmarked: next.bookmarked,
        starred: next.starred,
        hidden: next.hidden,
        readAt: next.readAt,
    }
}

export function usePaperActions({ showHidden, reloadOnUnbookmark = false, reloadOnUnstar = false, setPapers, load }: Params) {
    const queryClient = useQueryClient();
    const papersApi = usePapersApi();

    const invalidateFeedLists = useCallback(() => {
        void queryClient.invalidateQueries({ queryKey: queryKeys.feed.all, refetchType: 'none' });
    }, [queryClient]);

    const handleBookmark = useCallback(async (id: string) => {
        const res = await papersApi.toggleBookmark(id);
        if (res.paper) {
            setPapers((prev) => prev.map((p) => (p.id === id ? mergeToggleResult(p, res.paper!) : p)));
            if (reloadOnUnbookmark && !res.paper.bookmarked) await load();
            void queryClient.invalidateQueries({ queryKey: queryKeys.feed.bookmarksAll() });
            invalidateFeedLists();
        }
    }, [papersApi, queryClient, reloadOnUnbookmark, load, setPapers, invalidateFeedLists]);

    const handleStar = useCallback(async (id: string) => {
        const res = await papersApi.toggleStar(id);
        if (res.paper) {
            setPapers((prev) => prev.map((p) => (p.id === id ? mergeToggleResult(p, res.paper!) : p)));
            if (reloadOnUnstar && !res.paper.starred) await load();
            void queryClient.invalidateQueries({ queryKey: queryKeys.feed.starredAll() });
            invalidateFeedLists();
        }
    }, [papersApi, queryClient, load, reloadOnUnstar, setPapers, invalidateFeedLists]);

    const handleHide = useCallback(async (id: string) => {
        const res = await papersApi.toggleHide(id);
        if (res.paper) {
            setPapers((prev) => prev.map((p) => (p.id === id ? mergeToggleResult(p, res.paper!) : p)));
            if (!showHidden && res.paper.hidden) await load();
            invalidateFeedLists();
        }
    }, [papersApi, load, setPapers, showHidden, invalidateFeedLists]);

    const handleRead = useCallback(async (id: string) => {
        const res = await papersApi.markRead(id);
        if (res.paper) setPapers((prev) => prev.map((p) => (p.id === id ? mergeToggleResult(p, res.paper!) : p)));
    }, [papersApi, setPapers]);

    return {
        handleBookmark,
        handleStar,
        handleHide,
        handleRead,
    };
}
