import { getApiTopics } from '#lib/api/generated/client.ts';
import type { PageLoad } from './$types';

export const load: PageLoad = async () => ({ topics: (await getApiTopics()).data });
