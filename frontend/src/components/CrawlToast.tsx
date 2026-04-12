import type { CrawlToast as CrawlToastState } from '../types/ui'

type Props = {
    toast: CrawlToastState
    onClose: () => void
}

export function CrawlToast({ toast, onClose }: Props) {
    const tone =
        toast.status === 'done'
            ? 'bg-emerald-800'
            : toast.status === 'failed'
                ? 'bg-red-900'
                : 'bg-slate-800'

    const actionLabel =
        toast.action === 'backfill_arxiv'
            ? 'arXiv backfill'
            : toast.action === 'backfill_acl'
                ? 'ACL backfill'
                : 'Update all'

    const runningMessage =
        toast.action === 'backfill_arxiv'
            ? 'Fetching historical arXiv papers...'
            : toast.action === 'backfill_acl'
                ? 'Fetching all ACL collections...'
                : 'Fetching latest papers from arXiv and ACL...'

    const doneMessage =
        toast.action === 'update_all'
            ? 'Update done - enrichment and embedding are running in the background'
            : 'Backfill done - enrichment and embedding are running in the background'

    return (
        <div className={`fixed bottom-6 right-6 z-[200] flex w-[360px] max-w-[90vw] flex-col gap-2 rounded-xl p-4 text-sm text-white shadow-2xl ${tone}`}>
            <div className="flex items-start justify-between gap-3">
                <span className="font-semibold">
                    {toast.status === 'running' && `${actionLabel} in progress...`}
                    {toast.status === 'done' && `${actionLabel} complete`}
                    {toast.status === 'failed' && `${actionLabel} failed`}
                </span>
                <button onClick={onClose} className="text-lg leading-none text-white/70 hover:text-white">x</button>
            </div>

            {toast.status === 'running' && <span className="text-xs text-white/80">{runningMessage}</span>}
            {toast.status === 'done' && <span className="text-xs text-white/85">{doneMessage}</span>}
            {toast.status === 'failed' && <span className="text-xs text-white/85">{toast.error}</span>}
        </div>
    )
}
