import { GetApiPapersParams } from '#lib/api/generated/model/index.ts';

export type Filters = GetApiPapersParams & { view?: 'compact' };

const numeric = new Set(['days', 'topic', 'min', 'group', 'page']);

// Checked against the API's description, so a parameter from an old bookmark is dropped.
export function filtersFromUrl(params: URLSearchParams): Filters {
	const filters: Record<string, unknown> = {};
	for (const [key, raw] of params) {
		if (raw === '') continue;
		if (key === 'view') {
			if (raw === 'compact') filters.view = 'compact';
			continue;
		}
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

export function apiParams(filters: Filters): GetApiPapersParams {
	const { view: _view, ...params } = filters;
	return params;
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
