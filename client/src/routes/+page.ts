import { getApiPapers, getApiTopics } from '#lib/api/generated/client.ts';
import { loaded } from '#lib/api/ok.ts';
import { apiParams, filtersFromUrl } from '#lib/papers.ts';
import type { PageLoad } from './$types';

export const load: PageLoad = async ({ url }) => {
	const filters = filtersFromUrl(url.searchParams);
	const [papers, topics] = await Promise.all([getApiPapers(apiParams(filters)), getApiTopics()]);
	return { filters, papers: loaded(papers), topics: loaded(topics) };
};
