
import React from 'react'
import type { Cluster } from '../types/ui'

type Props = {
    q: string
    onQueryChange: (q: string) => void
    peerOnly: boolean
    onPeerOnlyChange: (next: boolean) => void
    showHidden: boolean
    onShowHiddenChange: (next: boolean) => void
    clusters: Cluster[]
    clusterId: string | undefined
    onClusterChange: (id: string | undefined) => void

}


export function FeedFilters({ q, onQueryChange, peerOnly, onPeerOnlyChange, showHidden, onShowHiddenChange, clusters, clusterId, onClusterChange }: Props) {

    // If there are clusters, always have one selected
    React.useEffect(() => {
        if (clusters.length > 0 && (!clusterId || !clusters.some(c => c.id === clusterId))) {
            onClusterChange(clusters[0].id)
        }
    }, [clusters, clusterId, onClusterChange])

    const selectedCluster = clusterId ? clusters.find((c) => c.id === clusterId) : undefined

    return (
        <div className="mb-5">
            {clusters.length === 0 ? (
                <div className="mb-3 rounded-lg border border-slate-200 bg-white p-2.5">
                    <div className="flex flex-wrap gap-2">
                        <button
                            type="button"
                            className="rounded-full border px-3 py-1.5 text-xs font-medium transition-colors border-slate-900 bg-slate-900 text-white"
                            disabled
                        >
                            No cluster
                        </button>
                    </div>
                </div>
            ) : (
                <div className="mb-3 rounded-lg border border-slate-200 bg-white p-2.5">
                    <div className="flex flex-wrap gap-2">
                        {clusters.map((c) => (
                            <button
                                key={c.id}
                                type="button"
                                onClick={() => onClusterChange(c.id)}
                                className={[
                                    'rounded-full border px-3 py-1.5 text-xs font-medium transition-colors',
                                    clusterId === c.id
                                        ? 'border-blue-600 bg-blue-600 text-white'
                                        : 'border-slate-200 bg-white text-slate-700 hover:bg-slate-100',
                                ].join(' ')}
                            >
                                {c.name}
                            </button>
                        ))}
                    </div>

                    {selectedCluster && selectedCluster.keywords.length > 0 && (
                        <div className="mt-2.5 flex flex-wrap gap-1.5">
                            {selectedCluster.keywords.map((phrase) => (
                                <span
                                    key={phrase}
                                    className="rounded-full bg-slate-100 px-2.5 py-1 text-xs text-slate-700"
                                >
                                    {phrase}
                                </span>
                            ))}
                        </div>
                    )}
                </div>
            )}

            <div className="flex flex-col gap-3 sm:flex-row sm:flex-wrap sm:items-center">
                <input
                    value={q}
                    onChange={(e) => onQueryChange(e.target.value)}
                    placeholder="Search title, abstract, authors..."
                    className="w-full min-w-0 flex-1 rounded-md border border-slate-300 px-3 py-2 text-sm"
                />
                <label className="flex w-full cursor-pointer items-center gap-2 text-sm text-slate-700 sm:w-auto sm:whitespace-nowrap">
                    <input type="checkbox" checked={peerOnly} onChange={(e) => onPeerOnlyChange(e.target.checked)} />
                    Peer-reviewed only
                </label>
                <label className="flex w-full cursor-pointer items-center gap-2 text-sm text-slate-700 sm:w-auto sm:whitespace-nowrap">
                    <input type="checkbox" checked={showHidden} onChange={(e) => onShowHiddenChange(e.target.checked)} />
                    Show hidden
                </label>
            </div>
        </div>
    )
}
