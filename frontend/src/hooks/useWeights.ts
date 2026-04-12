import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useSettingsApi } from '../api';
import type { Weights } from '../types/ui';
import { queryKeys } from './queryKeys';

export function useWeights() {
    const queryClient = useQueryClient();
    const settingsApi = useSettingsApi();

    const { data: weights } = useQuery({
        queryKey: queryKeys.weights.current(),
        queryFn: async () => {
            const w = await settingsApi.getWeights();
            return {
                recency: w.recency,
                citations: w.citations,
                keyword: w.keyword,
                venue: w.venue,
                velocity: w.velocity,
                author: w.author,
            } as Weights;
        },
    });

    const setWeights = (next: Weights) => {
        queryClient.setQueryData(queryKeys.weights.current(), next);
    };

    return { weights: weights || null, setWeights };
}
