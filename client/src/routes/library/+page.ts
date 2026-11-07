import { library } from '#lib/library/library.ts';
import { filtersFromUrl } from '#lib/papers.ts';
import type { PageLoad } from './$types';

export const load: PageLoad = async ({ url, depends }) => {
	depends('app:library');
	const filters = filtersFromUrl(url.searchParams);
	return { filters, papers: await library.libraryPage(filters) };
};
