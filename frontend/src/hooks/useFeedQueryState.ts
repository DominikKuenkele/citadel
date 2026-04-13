import { useState } from 'react'

export function useFeedQueryState() {
    const [q, setQ] = useState('')
    const [peerOnly, setPeerOnly] = useState(false)
    const [showHidden, setShowHidden] = useState(false)
    const [page, setPage] = useState(1)
    const [clusterId, setClusterId] = useState<string | undefined>(undefined)
    const [sortBy, setSortBy] = useState('relevancy')
    const [sortDir, setSortDir] = useState('desc')
    const [dateFrom, setDateFrom] = useState<Date | undefined>(undefined)
    const [dateTo, setDateTo] = useState<Date | undefined>(undefined)
    const [venues, setVenues] = useState<string[]>([])
    const [authors, setAuthors] = useState<string[]>([])

    return {
        q, setQ,
        peerOnly, setPeerOnly,
        showHidden, setShowHidden,
        page, setPage,
        clusterId, setClusterId,
        sortBy, setSortBy,
        sortDir, setSortDir,
        dateFrom, setDateFrom,
        dateTo, setDateTo,
        venues, setVenues,
        authors, setAuthors,
    }
}
