import { getApiTopics } from '#lib/api/generated/client.ts';
import { loaded } from '#lib/api/ok.ts';
import type { PageLoad } from './$types';

export const load: PageLoad = async () => ({ topics: loaded(await getApiTopics()) });
