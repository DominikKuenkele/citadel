import { ClustersPanel } from '../components/ClustersPanel'
import { TabLayout } from '../components/TabLayout'
import { useClusters } from '../hooks/useClusters'

export function ClustersRoute() {
    const { clusters, updateCluster, deleteCluster } = useClusters()

    return (
        <TabLayout
            title="Clusters"
            subtitle="Manage topic clusters used for semantic scoring in the feed."
        >
            <ClustersPanel
                clusters={clusters}
                updateCluster={updateCluster}
                deleteCluster={deleteCluster}
                showHeader={false}
            />
        </TabLayout>
    )
}
