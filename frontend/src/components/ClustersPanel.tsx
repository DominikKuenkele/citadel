import { useState } from 'react'
import type { Cluster } from '../types/ui'

type Props = {
    clusters: Cluster[]
    updateCluster: (cluster: Cluster) => Promise<void>
    deleteCluster: (id: string) => Promise<void>
    showHeader?: boolean
}

export function ClustersPanel({ clusters, updateCluster, deleteCluster, showHeader = true }: Props) {

    const [pendingClusterId, setPendingClusterId] = useState<string | null>(null)
    const [error, setError] = useState<string | null>(null)
    // editState: { [id]: { name, keywords: string[], newKeyword: string } }
    const [editState, setEditState] = useState<Record<string, { name: string; keywords: string[]; newKeyword: string }>>({})

    const getEditValues = (c: Cluster) => {
        if (editState[c.id]) {
            return editState[c.id]
        }
        return {
            name: c.name,
            keywords: c.keywords,
            newKeyword: '',
        }
    }

    const handleUpdateCluster = async (cluster: Cluster) => {
        setPendingClusterId(cluster.id)
        setError(null)
        try {
            await updateCluster(cluster)
            setEditState((s) => {
                const next = { ...s }
                delete next[cluster.id]
                return next
            })
        } catch (e) {
            const msg = e instanceof Error ? e.message : String(e)
            setError(`Failed to update cluster: ${msg}`)
        } finally {
            setPendingClusterId(null)
        }
    }

    const handleRemoveKeyword = (id: string, phrase: string) => {
        setEditState((s) => {
            const prev = getEditValues(clusters.find((c) => c.id === id)!)
            return {
                ...s,
                [id]: {
                    ...prev,
                    keywords: prev.keywords.filter((k) => k !== phrase),
                },
            }
        })
    }

    const handleAddKeyword = (id: string) => {
        setEditState((s) => {
            const prev = getEditValues(clusters.find((c) => c.id === id)!)
            const trimmed = prev.newKeyword.trim()
            if (!trimmed || prev.keywords.includes(trimmed)) return s
            return {
                ...s,
                [id]: {
                    ...prev,
                    keywords: [...prev.keywords, trimmed],
                    newKeyword: '',
                },
            }
        })
    }

    const handleKeywordInputKeyDown = (id: string, e: React.KeyboardEvent<HTMLInputElement>) => {
        if (e.key === 'Enter') {
            handleAddKeyword(id)
        }
    }

    const handleDeleteCluster = async (id: string) => {
        setPendingClusterId(id)
        setError(null)
        try {
            await deleteCluster(id)
            setEditState((s) => {
                const next = { ...s }
                delete next[id]
                return next
            })
        } catch (e) {
            const msg = e instanceof Error ? e.message : String(e)
            setError(`Failed to delete cluster: ${msg}`)
        } finally {
            setPendingClusterId(null)
        }
    }

    return (
        <div className="space-y-6">
            {showHeader && (
                <div>
                    <h2 className="mb-2 text-sm font-bold uppercase tracking-wider text-slate-500">Topic Clusters</h2>
                    <p className="mb-4 text-sm text-slate-600">
                        Each cluster is a named set of keywords. Select a cluster in the feed to rank papers by semantic relevance to those keywords.
                    </p>
                </div>
            )}

            {error && <div className="mb-4 rounded-md bg-red-50 p-3 text-sm text-red-600">{error}</div>}

            <div className="space-y-3">
                {clusters.map((c) => {
                    const { name, keywords, newKeyword } = getEditValues(c)
                    const hasChanges = name !== c.name || JSON.stringify(keywords) !== JSON.stringify(c.keywords)
                    return (
                        <div key={c.id} className="rounded-lg border border-slate-200 p-3">
                            <div className="mb-2 space-y-2">
                                <input
                                    type="text"
                                    placeholder="Cluster name"
                                    value={name}
                                    onChange={(e) => setEditState((s) => ({ ...s, [c.id]: { ...getEditValues(c), name: e.target.value } }))}
                                    disabled={pendingClusterId === c.id}
                                    className="w-full rounded-md border border-slate-300 px-3 py-1.5 text-sm disabled:opacity-60"
                                />
                                <div className="flex items-center gap-1.5 overflow-x-auto pb-1">
                                    {keywords.map((phrase) => (
                                        <span
                                            key={phrase}
                                            className="flex items-center rounded-full bg-blue-100 px-2.5 py-1 text-xs text-blue-800 mr-1"
                                        >
                                            {phrase}
                                            <button
                                                type="button"
                                                className="ml-1 text-xs text-blue-500 hover:text-red-500"
                                                onClick={() => handleRemoveKeyword(c.id, phrase)}
                                                aria-label={`Remove phrase ${phrase}`}
                                                disabled={pendingClusterId === c.id}
                                            >
                                                ×
                                            </button>
                                        </span>
                                    ))}
                                </div>
                            </div>
                            <div className="flex gap-2 mt-2 items-center">
                                <input
                                    type="text"
                                    value={newKeyword}
                                    onChange={(e) => setEditState((s) => ({ ...s, [c.id]: { ...getEditValues(c), newKeyword: e.target.value } }))}
                                    onKeyDown={(e) => handleKeywordInputKeyDown(c.id, e)}
                                    placeholder="Add phrase"
                                    disabled={pendingClusterId === c.id}
                                    className="rounded-md border border-slate-300 px-3 py-1.5 text-sm disabled:opacity-60 w-64"
                                    style={{ minWidth: 0, flex: '0 1 256px' }}
                                />
                                <button
                                    type="button"
                                    className="rounded-md bg-blue-600 px-3 py-1.5 text-sm text-white hover:bg-blue-700 disabled:opacity-60"
                                    onClick={() => handleAddKeyword(c.id)}
                                    disabled={pendingClusterId === c.id}
                                >
                                    Add
                                </button>
                                <button
                                    onClick={() => handleUpdateCluster({ ...c, name, keywords })}
                                    disabled={pendingClusterId === c.id || !hasChanges}
                                    className="flex-1 rounded-md bg-blue-600 px-3 py-1.5 text-sm text-white hover:bg-blue-700 disabled:opacity-60"
                                >
                                    {pendingClusterId === c.id ? 'Saving...' : 'Save'}
                                </button>
                                <button
                                    onClick={() => handleDeleteCluster(c.id)}
                                    disabled={pendingClusterId === c.id}
                                    className="rounded-md bg-red-50 px-3 py-1.5 text-sm text-red-600 hover:bg-red-100 disabled:opacity-60"
                                >
                                    {pendingClusterId === c.id ? '...' : 'Remove'}
                                </button>
                            </div>
                        </div>
                    )
                })}
            </div>

            <button
                onClick={() => {
                    const id = crypto.randomUUID()
                    handleUpdateCluster({ id, name: 'New Cluster', keywords: [] })
                }}
                className="text-sm text-blue-600 hover:text-blue-800"
            >
                + Add cluster
            </button>
        </div>
    )
}
