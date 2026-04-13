import type { Value } from '@bufbuild/protobuf/wkt'
import { timestampFromDate } from '@bufbuild/protobuf/wkt'
import { createClient } from '@connectrpc/connect'
import { createConnectTransport } from '@connectrpc/connect-web'
import { useMemo } from 'react'
import { useAuth } from 'react-oidc-context'
import { ClustersService } from './gen/papercrawler/v1/clusters_pb'
import { CrawlService } from './gen/papercrawler/v1/crawl_pb'
import { PaperService } from './gen/papercrawler/v1/paper_pb'
import { SettingsService } from './gen/papercrawler/v1/settings_pb'

export type ListPapersInput = {
    page: number
    pageSize: number
    q?: string
    peerReviewedOnly?: boolean
    includeHidden?: boolean
    starredOnly?: boolean
    minScore?: number
    clusterId?: string
    sortBy?: string
    sortDir?: string
    dateFrom?: Date
    dateTo?: Date
    venues?: string[]
    authors?: string[]
}

export function useAuthTransport() {
    const { user } = useAuth();
    const accessToken = import.meta.env.VITE_AUTH_DISABLED === 'true' ? undefined : user?.access_token;
    return useMemo(() => createConnectTransport({
        baseUrl: import.meta.env.VITE_API_URL ?? '/',
        fetch: (input: RequestInfo | URL, init?: RequestInit) => {
            const req: RequestInfo = input instanceof URL ? input.toString() : input;
            return authorizedFetch(req, init, accessToken);
        },
    }), [accessToken]);
}

export function usePaperClient() {
    const transport = useAuthTransport();
    return useMemo(() => createClient(PaperService, transport), [transport]);
}
export function useCrawlClient() {
    const transport = useAuthTransport();
    return useMemo(() => createClient(CrawlService, transport), [transport]);
}
export function useSettingsClient() {
    const transport = useAuthTransport();
    return useMemo(() => createClient(SettingsService, transport), [transport]);
}
export function useClustersClient() {
    const transport = useAuthTransport();
    return useMemo(() => createClient(ClustersService, transport), [transport]);
}


export function usePapersApi() {
    const client = usePaperClient();
    return useMemo(() => ({
        list: (input: ListPapersInput) => client.listPapers({
            ...input,
            dateFrom: input.dateFrom ? timestampFromDate(input.dateFrom) : undefined,
            dateTo: input.dateTo ? timestampFromDate(input.dateTo) : undefined,
        }),
        listBookmarks: (input: { page: number; pageSize: number }) => client.listBookmarks(input),
        listStarred: (input: { page: number; pageSize: number }) => client.listPapers({ ...input, starredOnly: true, includeHidden: true }),
        listNotDone: (input: { page: number; pageSize: number; includeHidden?: boolean }) => client.listNotDone({ ...input, includeHidden: input.includeHidden ?? true }),
        getBibtex: (paperId: string) => client.getBibtex({ paperId }),
        getSimilar: (paperId: string, n: number) => client.getSimilarPapers({ paperId, n }),
        toggleBookmark: (paperId: string) => client.toggleBookmark({ paperId }),
        toggleStar: (paperId: string) => client.toggleStar({ paperId }),
        toggleHide: (paperId: string) => client.toggleHide({ paperId }),
        markRead: (paperId: string) => client.markRead({ paperId }),
        searchVenues: (q: string, limit = 20) => client.searchVenues({ q, limit }),
    }), [client]);
}

export function useSettingsApi() {
    const client = useSettingsClient();
    return useMemo(() => ({
        getStats: () => client.getStats({}),
        getWeights: () => client.getWeights({}),
        updateWeights: (weights: { recency: number; citations: number; keyword: number; venue: number; velocity: number; author: number }) => client.updateWeights(weights),
        listSettings: () => client.listSettings({}),
        updateSetting: (key: string, value: Value) => client.updateSetting({ key, value }),
    }), [client]);
}

export function useCrawlApi() {
    const client = useCrawlClient();
    return useMemo(() => ({
        trigger: (options?: { arxivBackfill?: boolean; aclBackfill?: boolean }) => client.triggerCrawl({ arxivBackfill: options?.arxivBackfill ?? false, aclBackfill: options?.aclBackfill ?? false }),
        status: () => client.getCrawlStatus({}),
        listACLCollectionsStatus: () => client.listACLCollectionsStatus({}),
        reloadACLCollection: (collectionId: string, triggerNow = true) => client.reloadACLCollection({ collectionId, triggerNow }),
    }), [client]);
}

export function useClustersApi() {
    const client = useClustersClient();
    return useMemo(() => ({
        getClusters: () => client.getClusters({}),
        updateCluster: (cluster: { id: string; name: string; keywords: string[] }) => client.updateCluster({ cluster }),
        deleteCluster: (id: string) => client.deleteCluster({ id }),
    }), [client]);
}


export function authorizedFetch(input: RequestInfo, init: RequestInit = {}, accessToken?: string) {
    const headers = new Headers(init.headers);
    if (accessToken) {
        headers.set('Authorization', `Bearer ${accessToken}`);
    }
    return fetch(input, {
        ...init,
        headers,
    });
}