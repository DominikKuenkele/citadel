export type Cluster = {
    id: string
    name: string
    keywords: string[]
}

export type Weights = {
    recency: number
    citations: number
    keyword: number
    venue: number
    velocity: number
    author: number
}

export type FeedTab = 'feed' | 'bookmarks' | 'starred' | 'status' | 'clusters' | 'settings'

export interface CrawlToast {
    status: 'running' | 'done' | 'failed'
    action: 'update_all' | 'backfill_arxiv' | 'backfill_acl'
    error?: string
}

export type SettingsMap = Record<string, unknown>

export const DEFAULT_WEIGHTS: Weights = {
    recency: 0.15,
    citations: 0.10,
    keyword: 0.25,
    venue: 0.25,
    velocity: 0.15,
    author: 0.10,
}
