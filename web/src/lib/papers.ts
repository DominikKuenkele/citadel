import { GetApiPapersParams } from '#lib/api/generated/model/index.ts';

// The view and the group tree are the client's own; the shelf comes from the path.
// Unset, they are each page's default.
export type View = 'cards' | 'compact';
export type Filters = Omit<GetApiPapersParams, 'shelf'> & { view?: View; tree?: 'off' };

const numeric = new Set(['days', 'topic', 'min', 'group', 'page']);

// Checked against the API's description, so a parameter from an old bookmark is dropped.
export function filtersFromUrl(params: URLSearchParams): Filters {
	const filters: Record<string, unknown> = {};
	for (const [key, raw] of params) {
		if (raw === '') continue;
		if (key === 'view') {
			if (raw === 'compact' || raw === 'cards') filters.view = raw;
			continue;
		}
		if (key === 'tree') {
			if (raw === 'off') filters.tree = 'off';
			continue;
		}
		if (key === 'shelf') continue;
		const field = GetApiPapersParams.shape[key as keyof typeof GetApiPapersParams.shape];
		const parsed = field?.safeParse(numeric.has(key) ? Number(raw) : raw);
		if (parsed?.success) filters[key] = parsed.data;
	}
	return filters as Filters;
}

export function filtersToQuery(filters: Filters): string {
	const params = new URLSearchParams();
	for (const [key, value] of Object.entries(filters)) {
		if (value !== undefined && value !== '') params.set(key, String(value));
	}
	const query = params.toString();
	return query ? `?${query}` : '';
}

export function apiParams(
	filters: Filters,
	shelf?: GetApiPapersParams['shelf']
): GetApiPapersParams {
	const { view: _view, tree: _tree, ...params } = filters;
	return shelf ? { ...params, shelf } : params;
}

export function activeFilters(filters: Filters): number {
	return [
		filters.days !== undefined,
		filters.from !== undefined || filters.to !== undefined,
		filters.venue !== undefined,
		filters.topic !== undefined && filters.min !== undefined,
		(filters.sort ?? 'total') !== 'total' || (filters.dir ?? 'desc') !== 'desc'
	].filter(Boolean).length;
}
