import { error } from '@sveltejs/kit';
import { getApiGroups, getApiPapers, getApiTopics } from '#lib/api/generated/client.ts';
import { apiParams, filtersFromUrl } from '#lib/papers.ts';
import type { GetApiPapersParams } from '#lib/api/generated/model/index.ts';
import type { PageLoad } from './$types';

export type Shelf = NonNullable<GetApiPapersParams['shelf']>;

export const load: PageLoad = async ({ url, params }) => {
	const filters = filtersFromUrl(url.searchParams);
	const shelf: Shelf = params.shelf ?? 'library';
	const [papers, topics, groups] = await Promise.all([
		getApiPapers(apiParams(filters, shelf)),
		getApiTopics(),
		getApiGroups()
	]);
	if (papers.status !== 200) error(papers.status, 'The library could not be loaded.');
	return { filters, shelf, papers: papers.data, topics: topics.data, groups: groups.data };
};
