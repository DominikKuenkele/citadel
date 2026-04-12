import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { useClustersApi } from '../api';
import type { Cluster } from '../types/ui';
import { queryKeys } from './queryKeys';

export function useClusters() {
    const queryClient = useQueryClient();
    const clustersApi = useClustersApi();

    const { data: clusters = [], isLoading } = useQuery({
        queryKey: queryKeys.clusters.list(),
        queryFn: async () => {
            const r = await clustersApi.getClusters();
            return r.clusters as Cluster[];
        },
    });

    const updateClusterMutation = useMutation({
        mutationFn: (cluster: Cluster) => clustersApi.updateCluster(cluster),
        onSuccess: () => {
            queryClient.invalidateQueries({ queryKey: queryKeys.clusters.all });
        },
    });

    const deleteClusterMutation = useMutation({
        mutationFn: (id: string) => clustersApi.deleteCluster(id),
        onSuccess: () => {
            queryClient.invalidateQueries({ queryKey: queryKeys.clusters.all });
        },
    });

    return {
        clusters,
        loading: isLoading,
        updateCluster: async (cluster: Cluster) => {
            await updateClusterMutation.mutateAsync(cluster);
        },
        deleteCluster: async (id: string) => {
            await deleteClusterMutation.mutateAsync(id);
        },
    };
}
