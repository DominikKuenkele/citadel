import { error } from '@sveltejs/kit';
import { getApiGroups, getApiPapers, getApiTopics } from '#lib/api/generated/client.ts';
import { apiParams, filtersFromUrl } from '#lib/papers.ts';
import type { PageLoad } from './$types';

export const load: PageLoad = async ({ url }) => {
	const filters = filtersFromUrl(url.searchParams);
	const [papers, topics, groups] = await Promise.all([
		getApiPapers(apiParams(filters)),
		getApiTopics(),
		getApiGroups()
	]);
	if (papers.status !== 200) error(papers.status, 'The papers could not be loaded.');
	return { filters, papers: papers.data, topics: topics.data, groups: groups.data };
};
