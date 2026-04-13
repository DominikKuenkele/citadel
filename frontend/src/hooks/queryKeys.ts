export const queryKeys = {
    feed: {
        all: ['feed'] as const,
        list: (page: number, pageSize: number, q: string, peerOnly: boolean, showHidden: boolean, clusterId?: string, sortBy?: string, sortDir?: string, dateFrom?: Date, dateTo?: Date, venues?: string[], authors?: string[]) =>
            [...queryKeys.feed.all, 'list', { page, pageSize, q, peerOnly, showHidden, clusterId, sortBy, sortDir, dateFrom, dateTo, venues, authors }] as const,
        bookmarksAll: () => [...queryKeys.feed.all, 'bookmarks'] as const,
        bookmarks: (page: number, pageSize: number) =>
            [...queryKeys.feed.all, 'bookmarks', { page, pageSize }] as const,
        starredAll: () => [...queryKeys.feed.all, 'starred'] as const,
        starred: (page: number, pageSize: number) =>
            [...queryKeys.feed.all, 'starred', { page, pageSize }] as const,
    },
    clusters: {
        all: ['clusters'] as const,
        list: () => [...queryKeys.clusters.all, 'list'] as const,
    },
    weights: {
        all: ['weights'] as const,
        current: () => [...queryKeys.weights.all, 'current'] as const,
    },
    status: {
        all: ['status'] as const,
        stats: () => [...queryKeys.status.all, 'stats'] as const,
        aclCollections: () => [...queryKeys.status.all, 'aclCollections'] as const,
        notDone: (page: number, pageSize: number, includeHidden: boolean) =>
            [...queryKeys.status.all, 'notDone', { page, pageSize, includeHidden }] as const,
    },
    crawl: {
        all: ['crawl'] as const,
        status: () => [...queryKeys.crawl.all, 'status'] as const,
    },
}
