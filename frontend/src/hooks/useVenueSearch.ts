import { useEffect, useState } from 'react'
import { usePapersApi } from '../api'
import { useDebouncedValue } from './useDebouncedValue'

export function useVenueSearch(q: string) {
    const papersApi = usePapersApi()
    const debouncedQ = useDebouncedValue(q, 200)
    const [venues, setVenues] = useState<string[]>([])
    const [loading, setLoading] = useState(false)

    useEffect(() => {
        if (debouncedQ.trim() === '') {
            setVenues([])
            return
        }
        let cancelled = false
        setLoading(true)
        papersApi.searchVenues(debouncedQ, 20)
            .then(res => { if (!cancelled) setVenues(res.venues) })
            .catch(() => { if (!cancelled) setVenues([]) })
            .finally(() => { if (!cancelled) setLoading(false) })
        return () => { cancelled = true }
    }, [debouncedQ]) // eslint-disable-line react-hooks/exhaustive-deps

    return { venues, loading }
}
