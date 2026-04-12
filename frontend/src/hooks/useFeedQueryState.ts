import { useState } from 'react'

export function useFeedQueryState() {
    const [q, setQ] = useState('')
    const [peerOnly, setPeerOnly] = useState(false)
    const [showHidden, setShowHidden] = useState(false)
    const [page, setPage] = useState(1)
    const [clusterId, setClusterId] = useState<string | undefined>(undefined)

    return {
        q,
        setQ,
        peerOnly,
        setPeerOnly,
        showHidden,
        setShowHidden,
        page,
        setPage,
        clusterId,
        setClusterId,
    }
}
