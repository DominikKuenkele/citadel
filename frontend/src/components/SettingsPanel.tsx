import { useSettingsDialog } from '../hooks/useSettingsDialog'
import type { Weights } from '../types/ui'

type Props = {
    onClose?: () => void
    onWeightsChanged: (weights: Weights) => void
    inline?: boolean
    showHeader?: boolean
}

const WEIGHT_KEYS: Array<keyof Weights> = ['recency', 'citations', 'keyword', 'venue', 'velocity', 'author']

export function SettingsPanel({ onClose, onWeightsChanged, inline = false, showHeader = true }: Props) {
    const { settings, weights, setWeights, saving, error, save, saveWeights } = useSettingsDialog(onWeightsChanged)

    const row = (label: string, children: React.ReactNode) => (
        <div className="flex flex-col gap-2 border-b border-slate-100 py-2.5 sm:flex-row sm:items-center sm:gap-3">
            <span className="text-sm text-slate-700 sm:min-w-[200px]">{label}</span>
            {children}
        </div>
    )

    const section = (title: string) => (
        <div className="mb-1 mt-6 text-xs font-bold uppercase tracking-wider text-slate-500">{title}</div>
    )

    return (
        <div className={inline ? 'w-full' : 'fixed inset-0 z-[100] flex items-start justify-center overflow-y-auto bg-black/40 p-4 sm:p-8'}>
            <div className={inline ? 'w-full' : 'w-full max-w-[580px] rounded-xl bg-white p-4 shadow-2xl sm:p-7'}>
                {showHeader && (
                    <div className="mb-2 flex items-center justify-between">
                        <h2 className="text-xl font-bold">Settings</h2>
                        {onClose && <button onClick={onClose} className="text-2xl leading-none text-slate-500 hover:text-slate-700">x</button>}
                    </div>
                )}

                {error && <div className="mb-3 text-sm text-red-600">Error: {error}</div>}
                {!settings && !error && <div className="p-6 text-center text-slate-500">Loading...</div>}

                {settings && weights && (
                    <>
                        {section('Crawl')}
                        {row(
                            'arXiv categories (comma-separated)',
                            <input
                                type="text"
                                defaultValue={((settings.arxiv_categories as string[]) ?? []).join(', ')}
                                onBlur={(e) => save('arxiv_categories', e.target.value.split(',').map((s) => s.trim()).filter(Boolean))}
                                className="flex-1 rounded-md border border-slate-300 px-2 py-1 text-sm"
                            />
                        )}

                        {section('Ranking Weights')}
                        <div className="mb-2 text-xs text-slate-500">Weights are normalised automatically. Higher means more influence on score.</div>
                        {WEIGHT_KEYS.map((k) => (
                            <div key={k} className="flex flex-col gap-2 border-b border-slate-100 py-2 sm:flex-row sm:items-center sm:gap-3">
                                <span className="text-sm capitalize text-slate-700 sm:min-w-[90px]">{k}</span>
                                <input
                                    type="range"
                                    min="0"
                                    max="1"
                                    step="0.01"
                                    value={weights[k] ?? 0}
                                    onChange={(e) => setWeights((p) => (p ? { ...p, [k]: +e.target.value } : p))}
                                    className="w-full flex-1"
                                />
                                <input
                                    type="number"
                                    min="0"
                                    max="1"
                                    step="0.01"
                                    value={weights[k] ?? 0}
                                    onChange={(e) => setWeights((p) => (p ? { ...p, [k]: +e.target.value } : p))}
                                    className="w-20 rounded-md border border-slate-300 px-2 py-1 text-sm sm:w-16"
                                />
                            </div>
                        ))}

                        <div className="mt-3 flex justify-end">
                            <button onClick={saveWeights} disabled={saving._weights} className="rounded-md bg-blue-600 px-4 py-2 text-sm text-white hover:bg-blue-700 disabled:opacity-60">
                                {saving._weights ? 'Saving...' : 'Save Weights'}
                            </button>
                        </div>
                    </>
                )}
            </div>
        </div>
    )
}
