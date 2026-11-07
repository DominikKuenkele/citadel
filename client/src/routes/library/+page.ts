import { groups, libraryPage, topics } from '#lib/library/library.ts';
import { filtersFromUrl } from '#lib/papers.ts';
import type { PageLoad } from './$types';

export const load: PageLoad = async ({ url }) => {
	const filters = filtersFromUrl(url.searchParams);
	const [papers, topicList, tree] = await Promise.all([libraryPage(filters), topics(), groups()]);
	return { filters, papers, topics: topicList, groups: tree };
};
