import type { Page, Route } from '@playwright/test';
import type {
	getApiGroups,
	getApiMe,
	getApiPapers,
	getApiSettingsTiers,
	getApiSettingsVenues,
	getApiSettingsWeights,
	getApiTokens,
	getApiTopics,
	postApiGroups,
	putApiGroupsGroupIdPlace,
	putApiPapersPaperIdStar,
	putApiTopicsTopicIdPapersPaperIdSeed
} from '../src/lib/api/generated/client.ts';
import type {
	GroupItem,
	PaperItem,
	PaperPage,
	TierTable,
	TopicItem
} from '../src/lib/api/generated/model/index.ts';

// The client's paths, with the server's answers typed by the API so they can't drift from it. The
// server's own side is covered in server/test-e2e.
type ApiCall = (...args: never[]) => Promise<{ status: number; data: unknown }>;
type Answer<Call extends ApiCall> = Extract<Awaited<ReturnType<Call>>, { status: 200 }>['data'];

const paper = (paperId: number, title: string): PaperItem => ({
	paperId,
	title,
	authors: ['Ada Lovelace'],
	abstract: `The abstract of ${title}.`,
	publishedOn: '2026-03-01',
	datePrecision: 'day',
	tier: 'tier1',
	venue: 'ACL',
	link: `https://aclanthology.org/${paperId}`,
	score: {
		total: 0.8,
		components: [{ factor: 'recency', weight: 1, raw: 0.8, value: 0.8 }]
	}
});

const inLibrary = (item: PaperItem): PaperItem => ({
	...item,
	entry: { starred: true, groups: [1], hasPdf: false }
});

const papers = [paper(1, 'Parsing with grammars'), paper(2, 'Translating speech')];

const group = (groupId: number, name: string): GroupItem => ({
	groupId,
	name,
	depth: 0,
	path: [name],
	papers: 1
});

const topics: TopicItem[] = [{ topicId: 5, name: 'Syntax', seeds: [] }];

const tiers: TierTable = {
	mergeTargets: [],
	tierScores: [{ tier: 'tier1', value: 1 }],
	tiers: [
		{
			venue: 'acl',
			example: 'Annual Meeting of the ACL',
			papers: 3,
			tier: 'tier1',
			defaultTier: 'workshop',
			mergeable: false,
			aliases: []
		}
	]
};

const page_ = (items: PaperItem[]): PaperPage => ({
	papers: items,
	total: items.length,
	pageSize: 20
});

export type Call = { method: string; path: string; query: URLSearchParams; body: unknown };

// Starts answering for the server. `hold`, while set, keeps changes from being answered.
export async function fakeApi(page: Page) {
	const calls: Call[] = [];
	const state = { hold: Promise.resolve() };
	let groups = [group(1, 'Thesis'), group(3, 'Teaching')];

	const answer = <Call extends ApiCall>(route: Route, body: Answer<Call>) =>
		route.fulfill({ json: body });

	await page.route(
		(url) => url.pathname.startsWith('/api/'),
		async (route) => {
			const request = route.request();
			const url = new URL(request.url());
			const method = request.method();
			const path = url.pathname;
			calls.push({ method, path, query: url.searchParams, body: request.postDataJSON() });

			if (method !== 'GET') await state.hold;

			if (method === 'GET') {
				if (path === '/api/me') return answer<typeof getApiMe>(route, { name: 'ada' });
				if (path === '/api/topics') return answer<typeof getApiTopics>(route, topics);
				if (path === '/api/groups') return answer<typeof getApiGroups>(route, groups);
				if (path === '/api/tokens') return answer<typeof getApiTokens>(route, []);
				if (path === '/api/settings/tiers') return answer<typeof getApiSettingsTiers>(route, tiers);
				if (path === '/api/settings/venues')
					return answer<typeof getApiSettingsVenues>(route, { venues: [] });
				if (path === '/api/settings/weights')
					return answer<typeof getApiSettingsWeights>(route, {
						topic: 0.6,
						recency: 0.3,
						citations: 0.1,
						authors: 0.1,
						venue: 0.2
					});
				if (path === '/api/papers') {
					const q = url.searchParams.get('q')?.toLowerCase();
					const library = url.searchParams.has('shelf');
					const items = (library ? papers.map(inLibrary) : papers).filter(
						(p) => !q || p.title.toLowerCase().includes(q)
					);
					return answer<typeof getApiPapers>(route, page_(items));
				}
			}
			if (path.endsWith('/star')) {
				const { starred } = request.postDataJSON();
				return answer<typeof putApiPapersPaperIdStar>(route, {
					outcome: 'changed',
					entry: { starred, groups: [], hasPdf: false }
				});
			}
			if (method === 'POST' && path === '/api/groups') {
				groups = [...groups, group(2, request.postDataJSON().name)];
				return answer<typeof postApiGroups>(route, { outcome: 'changed', groups });
			}
			if (path === '/api/settings/tiers') return answer<typeof getApiSettingsTiers>(route, tiers);
			if (path.endsWith('/place'))
				return answer<typeof putApiGroupsGroupIdPlace>(route, { outcome: 'changed', groups });
			if (path.endsWith('/seed'))
				return answer<typeof putApiTopicsTopicIdPapersPaperIdSeed>(route, {
					outcome: 'changed',
					seed: 'positive'
				});
			return route.fulfill({ status: 501, body: `No fake for ${method} ${path}` });
		}
	);

	const changes = () => calls.filter((call) => call.method !== 'GET');
	return { calls, changes, state };
}
