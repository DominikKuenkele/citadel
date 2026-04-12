import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useCallback, useEffect, useState } from 'react'
import { useCrawlApi } from '../api'
import type { CrawlToast } from '../types/ui'
import { queryKeys } from './queryKeys'

type CrawlAction = 'update_all' | 'backfill_arxiv' | 'backfill_acl'

export function useCrawlStatus() {
    const queryClient = useQueryClient()
    const crawlApi = useCrawlApi()
    const [crawlToast, setCrawlToast] = useState<CrawlToast | null>(null)
    const [isPolling, setIsPolling] = useState(false)
    const [activeAction, setActiveAction] = useState<CrawlAction>('update_all')

    // Query to poll crawl status
    const { data: crawlStatus } = useQuery({
        queryKey: queryKeys.crawl.status(),
        queryFn: crawlApi.status,
        refetchInterval: isPolling ? 2000 : false, // Poll every 2 seconds if isPolling
        enabled: isPolling,
    })

    // Mutation to trigger crawl
    const triggerCrawlMutation = useMutation({
        mutationFn: (action: CrawlAction) => {
            const arxivBackfill = action === 'backfill_arxiv'
            const aclBackfill = action === 'backfill_acl'
            return crawlApi.trigger({ arxivBackfill, aclBackfill })
        },
        onSuccess: () => {
            setCrawlToast({ status: 'running', action: activeAction })
            setIsPolling(true)
        },
        onError: (e) => {
            setCrawlToast({ status: 'failed', action: activeAction, error: String(e) })
        },
    })

    useEffect(() => {
        if (!isPolling || !crawlStatus || crawlStatus.running) return

        setIsPolling(false)
        setCrawlToast({ status: 'done', action: activeAction })
        void queryClient.invalidateQueries({ queryKey: queryKeys.feed.all })
        void queryClient.invalidateQueries({ queryKey: queryKeys.status.all })
        setTimeout(() => setCrawlToast(null), 8000)
    }, [activeAction, crawlStatus, isPolling, queryClient])

    const handleUpdateAll = useCallback(async () => {
        if (triggerCrawlMutation.isPending) return
        setActiveAction('update_all')
        await triggerCrawlMutation.mutateAsync('update_all')
    }, [triggerCrawlMutation])

    const handleArxivBackfill = useCallback(async () => {
        if (triggerCrawlMutation.isPending) return
        setActiveAction('backfill_arxiv')
        await triggerCrawlMutation.mutateAsync('backfill_arxiv')
    }, [triggerCrawlMutation])

    const handleACLBackfill = useCallback(async () => {
        if (triggerCrawlMutation.isPending) return
        setActiveAction('backfill_acl')
        await triggerCrawlMutation.mutateAsync('backfill_acl')
    }, [triggerCrawlMutation])

    const dismissCrawlToast = useCallback(() => {
        setIsPolling(false)
        setCrawlToast(null)
    }, [])

    return {
        crawlToast,
        crawlRunning: isPolling || triggerCrawlMutation.isPending,
        handleUpdateAll,
        handleArxivBackfill,
        handleACLBackfill,
        dismissCrawlToast,
    }
}
