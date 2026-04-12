import { useQueryClient } from '@tanstack/react-query'
import { SettingsPanel } from '../components/SettingsPanel'
import { TabLayout } from '../components/TabLayout'
import { queryKeys } from '../hooks/queryKeys'

export function SettingsRoute() {
    const queryClient = useQueryClient()

    return (
        <TabLayout
            title="Settings"
            subtitle="Configure crawl inputs and ranking weights."
        >
            <SettingsPanel
                inline
                showHeader={false}
                onWeightsChanged={() => {
                    void queryClient.invalidateQueries({ queryKey: queryKeys.weights.all })
                }}
            />
        </TabLayout>
    )
}
