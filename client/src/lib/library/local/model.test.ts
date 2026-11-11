import { describe, expect, it } from 'vitest';
import type { GroupItem, PaperItem, SyncedPaper } from '#lib/api/generated/model/index.ts';
import {
	applyChange,
	listPage,
	pulled,
	replay,
	temporaryGroupId,
	withRealIds,
	venueSuggestions,
	type Snapshot
} from './model.ts';

function paper(paperId: number, fields: Partial<PaperItem> = {}): SyncedPaper {
	return {
		paper: {
			paperId,
			title: `Paper ${paperId}`,
			authors: ['Ada Lovelace'],
			abstract: 'About grammars.',
			publishedOn: '2026-01-01',
			datePrecision: 'day',
			tier: 'preprint',
			score: { total: paperId / 100, components: [] },
			entry: { starred: true, groups: [], hasPdf: false },
			...fields
		}
	};
}

const group = (groupId: number, name: string, parentId?: number): GroupItem => ({
	groupId,
	name,
	depth: parentId === undefined ? 0 : 1,
	path: [],
	papers: 0,
	...(parentId === undefined ? {} : { parentId })
});

const library: Snapshot = {
	revision: 1,
	papers: [
		paper(1),
		paper(2, { entry: { status: 'toRead', starred: true, groups: [11], hasPdf: false } }),
		paper(3, { entry: { status: 'haveRead', starred: false, groups: [], hasPdf: true } })
	],
	groups: [group(10, 'Thesis'), group(11, 'Related', 10), group(12, 'Teaching')]
};

const ids = (s: Snapshot) => s.papers.map((p) => p.paper.paperId);
const tree = (s: Snapshot) => s.groups.map((g) => `${g.depth}:${g.path.join('/')}=${g.papers}`);

describe('changes to the library', () => {
	it('lets a paper leave once nothing holds it there', () => {
		const { snapshot } = applyChange(library, { change: 'setStar', paperId: 1, starred: false });
		expect(ids(snapshot)).toEqual([2, 3]);
	});

	it('keeps a paper while a status, a group or a PDF holds it', () => {
		const { snapshot } = applyChange(library, { change: 'setStar', paperId: 2, starred: false });
		expect(ids(snapshot)).toEqual([1, 2, 3]);
		const kept = applyChange(library, { change: 'setStatus', paperId: 3 }).snapshot;
		expect(ids(kept)).toEqual([1, 2, 3]);
		expect(kept.papers[2]?.paper.entry?.status).toBeUndefined();
	});

	it('counts a group with its subgroups, a paper in several of them once', () => {
		const joined = replay(library, [
			{ change: 'joinGroup', paperId: 2, groupId: 10 },
			{ change: 'joinGroup', paperId: 1, groupId: 11 }
		]);
		expect(tree(joined)).toEqual(['0:Thesis=2', '1:Thesis/Related=2', '0:Teaching=0']);
	});

	it('refuses a group that is gone', () => {
		const { snapshot, refused } = applyChange(library, {
			change: 'joinGroup',
			paperId: 1,
			groupId: 99
		});
		expect(refused).toBe('That group no longer exists.');
		expect(snapshot).toBe(library);
	});

	it('creates groups under temporary ids, and refuses a name taken beside them', () => {
		const { snapshot } = applyChange(library, {
			change: 'createGroup',
			groupId: -1,
			parent: 10,
			name: ' New '
		});
		expect(tree(snapshot)).toContain('1:Thesis/New=0');
		const again = applyChange(snapshot, {
			change: 'createGroup',
			groupId: -2,
			parent: 10,
			name: 'New'
		});
		expect(again.refused).toBe('There already is a group New there.');
	});

	it('moves a group among its new siblings, but never below itself', () => {
		const { snapshot } = applyChange(library, {
			change: 'moveGroup',
			groupId: 12,
			position: 0
		});
		expect(snapshot.groups.map((g) => g.name)).toEqual(['Teaching', 'Thesis', 'Related']);
		const nested = applyChange(library, {
			change: 'moveGroup',
			groupId: 12,
			parent: 10,
			position: 0
		});
		expect(nested.snapshot.groups.map((g) => g.path.join('/'))).toEqual([
			'Thesis',
			'Thesis/Teaching',
			'Thesis/Related'
		]);
		const below = applyChange(library, {
			change: 'moveGroup',
			groupId: 10,
			parent: 11,
			position: 0
		});
		expect(below.refused).toBe("A group can't move below itself.");
	});

	it('deletes a group with its subgroups, and papers only they held', () => {
		const held = replay(library, [
			{ change: 'setStar', paperId: 2, starred: false },
			{ change: 'setStatus', paperId: 2 }
		]);
		const { snapshot } = applyChange(held, { change: 'deleteGroup', groupId: 10 });
		expect(snapshot.groups.map((g) => g.name)).toEqual(['Teaching']);
		expect(ids(snapshot)).toEqual([1, 3]);
	});

	it('answers with the entry, also for a paper not here yet', () => {
		const { entry, snapshot } = applyChange(library, {
			change: 'setStar',
			paperId: 99,
			starred: true
		});
		expect(entry).toEqual({ starred: true, groups: [], hasPdf: false });
		expect(ids(snapshot)).toEqual([1, 2, 3]);
		expect(
			applyChange(library, { change: 'setStar', paperId: 1, starred: false }).entry
		).toBeUndefined();
	});

	it('shows a PDF as there from the moment it is asked for', () => {
		const linked = applyChange(library, { change: 'linkPdf', paperId: 1 }).snapshot;
		expect(linked.papers[0]?.paper.entry?.hasPdf).toBe(true);
		const removed = applyChange(library, { change: 'removePdf', paperId: 3 });
		expect(removed.entry).toEqual({
			status: 'haveRead',
			starred: false,
			groups: [],
			hasPdf: false
		});
	});

	it('gives queued changes the real ids of new groups', () => {
		const changes = withRealIds(
			[
				{ change: 'joinGroup', paperId: 1, groupId: -1 },
				{ change: 'createGroup', groupId: -2, parent: -1, name: 'Under' },
				{ change: 'setStar', paperId: 1, starred: true }
			],
			new Map([[-1, 42]])
		);
		expect(changes).toEqual([
			{ change: 'joinGroup', paperId: 1, groupId: 42 },
			{ change: 'createGroup', groupId: -2, parent: 42, name: 'Under' },
			{ change: 'setStar', paperId: 1, starred: true }
		]);
	});
});

describe('pulling', () => {
	const answer = {
		revision: 7,
		papers: [paper(2, { title: 'Newer' }), paper(4)],
		removed: [1],
		groups: [group(12, 'Teaching')]
	};

	it('puts what changed over what was there', () => {
		const next = pulled(library, answer, false);
		expect(next.revision).toBe(7);
		expect(ids(next).toSorted()).toEqual([2, 3, 4]);
		expect(next.papers.find((p) => p.paper.paperId === 2)?.paper.title).toBe('Newer');
		expect(next.groups.map((g) => g.name)).toEqual(['Teaching']);
	});

	it('replaces everything when pulling the whole library', () => {
		expect(ids(pulled(library, answer, true))).toEqual([2, 4]);
	});

	it('finds an id no group has', () => {
		expect(temporaryGroupId(library)).toBe(-1);
		const created = applyChange(library, { change: 'createGroup', groupId: -1, name: 'New' });
		expect(temporaryGroupId(created.snapshot)).toBe(-2);
	});
});

describe('listing the library', () => {
	const titles = (filters: Parameters<typeof listPage>[1]) =>
		listPage(library, filters).papers.map((p) => p.paperId);

	it('sorts by score, best first, unless asked otherwise', () => {
		expect(titles({})).toEqual([3, 2, 1]);
		expect(titles({ dir: 'asc' })).toEqual([1, 2, 3]);
	});

	it('filters by status, star and group with its subgroups, and combines them', () => {
		expect(titles({ shelf: 'reading-list' })).toEqual([2]);
		expect(titles({ shelf: 'read' })).toEqual([3]);
		expect(titles({ starred: true })).toEqual([2, 1]);
		expect(titles({ shelf: 'reading-list', starred: true })).toEqual([2]);
		expect(titles({ group: 10 })).toEqual([2]);
	});

	it('finds word prefixes in title, abstract and authors, all of them', () => {
		expect(titles({ q: 'gramm love', sort: 'total' })).toEqual([3, 2, 1]);
		expect(titles({ q: 'paper 2' })).toEqual([2]);
		expect(titles({ q: 'ammars' })).toEqual([]);
	});

	it('orders search results by how well they match, as the server does', () => {
		const found = {
			...library,
			papers: [paper(1, { title: 'Grammar induction' }), paper(2, { authors: ['Grace Grammarly'] })]
		};
		const order = (filters: Parameters<typeof listPage>[1]) =>
			listPage(found, filters).papers.map((p) => p.paperId);
		expect(order({ q: 'gramma' })).toEqual([1, 2]);
		expect(order({ q: 'gramma', sort: 'total' })).toEqual([2, 1]);
		expect(listPage(found, { q: 'grammar induction' }).papers[0]?.score.textMatch).toBe(1);
	});

	it('finds words joined by punctuation, as the text is split there too', () => {
		const joined = { ...library, papers: [paper(1, { title: 'Multi-turn GPT-4 revision' })] };
		expect(listPage(joined, { q: 'multi-turn' }).total).toBe(1);
		expect(listPage(joined, { q: 'gpt-4' }).total).toBe(1);
	});

	it('filters by the venue the server files a paper under, not by its name', () => {
		const venues = {
			...library,
			papers: [
				paper(1, { venue: 'Annual Meeting of the ACL', venueKey: 'acl' }),
				paper(2, { venue: 'Oracle Papers', venueKey: 'oracle' })
			]
		};
		expect(listPage(venues, { venue: 'ACL' }).papers.map((p) => p.paperId)).toEqual([1]);
		expect(venueSuggestions(venues, 'annual')).toEqual([
			{ venue: 'acl', papers: 1, example: 'Annual Meeting of the ACL' }
		]);
	});

	it('pages', () => {
		const many = { ...library, papers: Array.from({ length: 25 }, (_, i) => paper(i + 1)) };
		expect(listPage(many, {}).papers).toHaveLength(20);
		expect(listPage(many, {}, 2).papers).toHaveLength(5);
		expect(listPage(many, {}).total).toBe(25);
	});
});
