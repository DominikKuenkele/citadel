import { getApiStatus } from '#lib/api/generated/client.ts';
import type { PageLoad } from './$types';

export const load: PageLoad = async () => ({ status: (await getApiStatus()).data });
