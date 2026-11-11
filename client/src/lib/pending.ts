import { navigating, page } from '$app/state';
import { displayFromUrl, filtersFromUrl, type Filters } from '#lib/papers.ts';

const target = () => (navigating.to?.route.id === page.route.id ? navigating.to : null);

// The filters as the user just set them: controls show those at once, not when the list arrives.
export function shownFilters(): Filters {
	const { searchParams } = target()?.url ?? page.url;
	return { ...filtersFromUrl(searchParams), ...displayFromUrl(searchParams) };
}

export const reloading = () => target() !== null;

export const shownPath = () => navigating.to?.url.pathname ?? page.url.pathname;
