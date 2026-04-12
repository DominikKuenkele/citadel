import { useEffect, useState } from 'react'
import { useSettingsApi } from '../api'
import type { SettingsMap, Weights } from '../types/ui'
import { jsToValue, settingsFromResponse } from '../utils/settingsValues'

export function useSettingsDialog(onWeightsChanged: (w: Weights) => void) {
    const [settings, setSettings] = useState<SettingsMap | null>(null)
    const [weights, setWeights] = useState<Weights | null>(null)
    const [saving, setSaving] = useState<Record<string, boolean>>({})
    const [error, setError] = useState<string | null>(null)
    const settingsApi = useSettingsApi()

    useEffect(() => {
        Promise.all([settingsApi.listSettings(), settingsApi.getWeights()])
            .then(([s, w]) => {
                setSettings(settingsFromResponse(s.settings))
                setWeights({
                    recency: w.recency,
                    citations: w.citations,
                    keyword: w.keyword,
                    venue: w.venue,
                    velocity: w.velocity,
                    author: w.author,
                })
            })
            .catch((e) => setError(String(e)))
    }, [settingsApi])

    const save = async (key: string, value: unknown) => {
        setSaving((p) => ({ ...p, [key]: true }))
        try {
            await settingsApi.updateSetting(key, jsToValue(value))
        } catch (e) {
            setError(String(e))
        } finally {
            setSaving((p) => ({ ...p, [key]: false }))
        }
    }

    const saveWeights = async () => {
        if (!weights) return
        setSaving((p) => ({ ...p, _weights: true }))
        try {
            await settingsApi.updateWeights(weights)
            onWeightsChanged(weights)
        } catch (e) {
            setError(String(e))
        } finally {
            setSaving((p) => ({ ...p, _weights: false }))
        }
    }

    return {
        settings,
        weights,
        setWeights,
        saving,
        error,
        save,
        saveWeights,
    }
}
