import { CrawlToast } from '../components/CrawlToast'
import { StatusPanel } from '../components/StatusPanel'
import { TabLayout } from '../components/TabLayout'
import { useCrawlStatus } from '../hooks/useCrawlStatus'

export function StatusRoute() {
    const { crawlToast, crawlRunning, handleUpdateAll, handleArxivBackfill, handleACLBackfill, dismissCrawlToast } = useCrawlStatus()

    return (
        <TabLayout
            title="Status"
            subtitle="Monitor pipeline state and crawl progress."
            actions={(
                <div className="flex items-center gap-2">
                    <button
                        onClick={() => {
                            void handleACLBackfill()
                        }}
                        disabled={crawlRunning}
                        className="rounded-md bg-orange-600 px-3 py-1.5 text-sm text-white hover:bg-orange-700 disabled:cursor-not-allowed disabled:opacity-60"
                    >
                        {crawlRunning ? 'Running...' : 'Backfill ACL'}
                    </button>
                    <button
                        onClick={() => {
                            void handleArxivBackfill()
                        }}
                        disabled={crawlRunning}
                        className="rounded-md bg-amber-600 px-3 py-1.5 text-sm text-white hover:bg-amber-700 disabled:cursor-not-allowed disabled:opacity-60"
                    >
                        {crawlRunning ? 'Running...' : 'Backfill arXiv'}
                    </button>
                    <button
                        onClick={() => {
                            void handleUpdateAll()
                        }}
                        disabled={crawlRunning}
                        className="rounded-md bg-blue-600 px-3 py-1.5 text-sm text-white hover:bg-blue-700 disabled:cursor-not-allowed disabled:opacity-60"
                    >
                        {crawlRunning ? 'Running...' : 'Update All'}
                    </button>
                </div>
            )}
        >
            <StatusPanel showHeader={false} />
            {crawlToast && <CrawlToast toast={crawlToast} onClose={dismissCrawlToast} />}
        </TabLayout>
    )
}
