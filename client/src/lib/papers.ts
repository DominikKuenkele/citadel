import { GetApiPapersParams } from '#lib/api/generated/model/index.ts';

export type View = 'cards' | 'compact';
export type Filters = Omit<GetApiPapersParams, 'page'> & { view?: View; tree?: 'off' };

// Search results come by how well they match, other lists by their total, as on the server.
export const sortOf = (filters: Filters) => filters.sort ?? (filters.q?.trim() ? 'text' : 'total');

const numeric = new Set(['days', 'topic', 'min', 'group']);
const keys = (
	Object.keys(GetApiPapersParams.shape) as (keyof typeof GetApiPapersParams.shape)[]
).filter((key) => key !== 'page');

// Checked against the API's description, so a parameter from an old bookmark is dropped. Read
// one by one, so that SvelteKit reloads for these and no others.
export function filtersFromUrl(params: Pick<URLSearchParams, 'get'>): Filters {
	const filters: Record<string, unknown> = {};
	for (const key of keys) {
		const raw = params.get(key);
		if (!raw) continue;
		if (key === 'starred') {
			if (raw === 'true') filters.starred = true;
			continue;
		}
		const field = GetApiPapersParams.shape[key];
		const parsed = field.safeParse(numeric.has(key) ? Number(raw) : raw);
		if (parsed.success) filters[key] = parsed.data;
	}
	return filters as Filters;
}

export function displayFromUrl(
	params: Pick<URLSearchParams, 'get'>
): Pick<Filters, 'view' | 'tree'> {
	const view = params.get('view');
	const tree = params.get('tree');
	return {
		...(view === 'compact' || view === 'cards' ? { view } : {}),
		...(tree === 'off' ? { tree } : {})
	};
}

export function filtersToQuery(filters: Filters): string {
	const params = new URLSearchParams();
	for (const [key, value] of Object.entries(filters)) {
		if (value !== undefined && value !== '' && value !== false) params.set(key, String(value));
	}
	const query = params.toString();
	return query ? `?${query}` : '';
}

export function apiParams(filters: Filters, shelf?: Filters['shelf']): GetApiPapersParams {
	const { view: _view, tree: _tree, ...params } = filters;
	return shelf && !params.shelf ? { ...params, shelf } : params;
}
