import { useQuery, useQueryClient } from '@tanstack/react-query'
import { usePapersApi } from '../api'
import type { Paper } from '../gen/papercrawler/v1/paper_pb'
import { queryKeys } from './queryKeys'

type FeedParams = {
    page: number
    pageSize: number
    q: string
    peerOnly: boolean
    showHidden: boolean
    clusterId?: string
    sortBy?: string
    sortDir?: string
    dateFrom?: Date
    dateTo?: Date
    venues?: string[]
    authors?: string[]
}

type BookmarksParams = {
    page: number
    pageSize: number
}

type StarredParams = {
    page: number
    pageSize: number
}

type QueryData = {
    papers: Paper[]
    total: number
}

export function useListQuery(queryKey: readonly unknown[], queryFn: () => Promise<QueryData>) {
    const queryClient = useQueryClient();
    const { data, isLoading, error } = useQuery({
        queryKey,
        queryFn,
    });

    const setPapers: React.Dispatch<React.SetStateAction<Paper[]>> = (next) => {
        queryClient.setQueryData(queryKey, (current: QueryData | undefined) => {
            const prevPapers = current?.papers ?? [];
            const nextPapers = typeof next === 'function' ? next(prevPapers) : next;
            return {
                papers: nextPapers,
                total: current?.total ?? nextPapers.length,
            };
        });
    };

    return {
        papers: data?.papers || [],
        setPapers,
        total: data?.total || 0,
        loading: isLoading,
        error: error ? String(error) : null,
        load: async () => {
            await queryClient.refetchQueries({ queryKey });
        },
    };
}

export function useFeedList({ page, pageSize, q, peerOnly, showHidden, clusterId, sortBy, sortDir, dateFrom, dateTo, venues, authors }: FeedParams) {
    const papersApi = usePapersApi();
    return useListQuery(
        queryKeys.feed.list(page, pageSize, q, peerOnly, showHidden, clusterId, sortBy, sortDir, dateFrom, dateTo, venues, authors),
        () => papersApi.list({ page, pageSize, q, peerReviewedOnly: peerOnly, includeHidden: showHidden, clusterId, sortBy, sortDir, dateFrom, dateTo, venues, authors }),
    )
}

export function useBookmarksList({ page, pageSize }: BookmarksParams) {
    const papersApi = usePapersApi();
    return useListQuery(
        queryKeys.feed.bookmarks(page, pageSize),
        () => papersApi.listBookmarks({ page, pageSize }),
    )
}

export function useStarredList({ page, pageSize }: StarredParams) {
    const papersApi = usePapersApi();
    return useListQuery(
        queryKeys.feed.starred(page, pageSize),
        () => papersApi.listStarred({ page, pageSize }),
    )
}
