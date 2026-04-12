import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useCrawlApi, usePapersApi, useSettingsApi } from '../api'
import { queryKeys } from './queryKeys'

export function useStatusData() {
    const queryClient = useQueryClient()
    const crawlApi = useCrawlApi()
    const papersApi = usePapersApi()
    const settingsApi = useSettingsApi()
    const [showNotDone, setShowNotDone] = useState(false)
    const [notDonePage, setNotDonePage] = useState(1)
    const notDonePageSize = 100
    const includeHidden = true

    const { data: stats, isLoading, error } = useQuery({
        queryKey: queryKeys.status.stats(),
        queryFn: async () => {
            const s = await settingsApi.getStats()
            return s
        },
    })

    const { data: notDoneResp, isLoading: loadingNotDone } = useQuery({
        queryKey: queryKeys.status.notDone(notDonePage, notDonePageSize, includeHidden),
        queryFn: () => papersApi.listNotDone({ page: notDonePage, pageSize: notDonePageSize, includeHidden }),
        enabled: showNotDone, // Only fetch when toggled on
    })

    const {
        data: aclCollectionsResp,
        isLoading: loadingACLCollections,
        error: aclCollectionsError,
    } = useQuery({
        queryKey: queryKeys.status.aclCollections(),
        queryFn: () => crawlApi.listACLCollectionsStatus(),
    })

    const reloadCollectionMutation = useMutation({
        mutationFn: (collectionId: string) => crawlApi.reloadACLCollection(collectionId, true),
        onSuccess: async () => {
            await Promise.all([
                queryClient.invalidateQueries({ queryKey: queryKeys.status.aclCollections() }),
                queryClient.invalidateQueries({ queryKey: queryKeys.crawl.status() }),
            ])
        },
    })

    const notDone = notDoneResp?.papers ?? []
    const notDoneTotal = Number(notDoneResp?.total ?? 0)
    const hasPrevNotDonePage = notDonePage > 1
    const hasNextNotDonePage = notDonePage * notDonePageSize < notDoneTotal

    const stateCounts = stats
        ? Object.fromEntries(
            Object.entries(stats.pipelineStateCounts)
                .filter(([state]) => !state.startsWith('_'))
                .map(([state, count]) => [state, Number(count)]),
        )
        : {}

    const toggleNotDone = async () => {
        setShowNotDone((prev) => {
            const next = !prev
            if (next) setNotDonePage(1)
            return next
        })
    }

    const nextNotDonePage = () => {
        if (!hasNextNotDonePage) return
        setNotDonePage((p) => p + 1)
    }

    const prevNotDonePage = () => {
        if (!hasPrevNotDonePage) return
        setNotDonePage((p) => p - 1)
    }

    const reload = () => {
        queryClient.invalidateQueries({ queryKey: queryKeys.status.all })
    }

    const reloadACLCollection = async (collectionId: string) => {
        await reloadCollectionMutation.mutateAsync(collectionId)
    }

    return {
        stats: stats || null,
        error: error ? String(error) : null,
        aclCollectionsError: aclCollectionsError ? String(aclCollectionsError) : null,
        loading: isLoading,
        loadingNotDone,
        loadingACLCollections,
        showNotDone,
        notDone,
        notDoneTotal,
        notDonePage,
        notDonePageSize,
        aclCollections: aclCollectionsResp?.collections ?? [],
        aclSourceRevision: aclCollectionsResp?.sourceRevision ?? null,
        reloadingCollectionId: reloadCollectionMutation.isPending ? reloadCollectionMutation.variables : null,
        hasPrevNotDonePage,
        hasNextNotDonePage,
        stateCounts,
        reload,
        reloadACLCollection,
        toggleNotDone,
        nextNotDonePage,
        prevNotDonePage,
    }
}
