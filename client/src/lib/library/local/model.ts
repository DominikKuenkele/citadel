// The apps' library is the last pull from the server with the changes made since replayed on top.
// These rules mirror the server's closely enough to show a change at once; when they differ, the
// server has the last word on the next sync.
import type {
	Change,
	GroupItem,
	LibraryEntry,
	PaperItem,
	PaperPage,
	SyncChanges,
	SyncedPaper,
	VenueSuggestion
} from '#lib/api/generated/model/index.ts';
import { sortOf, type Filters } from '#lib/papers.ts';

export type Snapshot = { revision: number; papers: SyncedPaper[]; groups: GroupItem[] };

// PDFs travel on their own, as files, so these two are no Changes of the sync API.
export type Queued =
	Change | { change: 'linkPdf'; paperId: number } | { change: 'removePdf'; paperId: number };

export type Applied = { snapshot: Snapshot; entry?: LibraryEntry; refused?: string };

export const emptySnapshot: Snapshot = { revision: 0, papers: [], groups: [] };
const pageSize = 20;

const holdsAnything = (entry: LibraryEntry) =>
	entry.status !== undefined || entry.starred || entry.groups.length > 0 || entry.hasPdf;

const subgroups = (groups: GroupItem[], root: number): Set<number> => {
	const found = new Set([root]);
	for (const group of groups) {
		// The tree's order has parents before their children.
		if (group.parentId !== undefined && found.has(group.parentId)) found.add(group.groupId);
	}
	return found;
};

function rebuilt(groups: GroupItem[], papers: SyncedPaper[]): GroupItem[] {
	const tree: GroupItem[] = [];
	const visit = (parentId: number | undefined, depth: number, path: string[]) => {
		for (const group of groups.filter((g) => g.parentId === parentId)) {
			tree.push({ ...group, depth, path: [...path, group.name] });
			visit(group.groupId, depth + 1, [...path, group.name]);
		}
	};
	visit(undefined, 0, []);
	return tree.map((group) => {
		const inIt = subgroups(tree, group.groupId);
		const count = papers.filter((p) => p.paper.entry?.groups.some((g) => inIt.has(g))).length;
		return { ...group, papers: count };
	});
}

function withEntry(
	snapshot: Snapshot,
	paperId: number,
	change: (entry: LibraryEntry) => LibraryEntry
): Applied {
	const held = snapshot.papers.find((p) => p.paper.paperId === paperId)?.paper.entry;
	const entry = change(held ?? { starred: false, groups: [], hasPdf: false });
	const stays = holdsAnything(entry);
	const papers = snapshot.papers.flatMap((synced) => {
		if (synced.paper.paperId !== paperId) return [synced];
		return stays ? [{ ...synced, paper: { ...synced.paper, entry } }] : [];
	});
	const next = { ...snapshot, papers, groups: rebuilt(snapshot.groups, papers) };
	return stays ? { snapshot: next, entry } : { snapshot: next };
}

const taken = (groups: GroupItem[], parent: number | undefined, name: string, except?: number) =>
	groups.some((g) => g.parentId === parent && g.name === name && g.groupId !== except);

const nameRefusal = (name: string) => `There already is a group ${name} there.`;

export function applyChange(snapshot: Snapshot, change: Queued): Applied {
	const { groups } = snapshot;
	const known = (id: number) => groups.some((g) => g.groupId === id);
	switch (change.change) {
		case 'setStar':
			return withEntry(snapshot, change.paperId, (e) => ({ ...e, starred: change.starred }));
		case 'setStatus':
			return withEntry(snapshot, change.paperId, ({ status: _old, ...rest }) =>
				change.status ? { ...rest, status: change.status } : rest
			);
		case 'joinGroup':
			if (!known(change.groupId)) return { snapshot, refused: 'That group no longer exists.' };
			return withEntry(snapshot, change.paperId, (e) => ({
				...e,
				groups: [...new Set([...e.groups, change.groupId])]
			}));
		case 'leaveGroup':
			return withEntry(snapshot, change.paperId, (e) => ({
				...e,
				groups: e.groups.filter((g) => g !== change.groupId)
			}));
		case 'createGroup': {
			const name = change.name.trim();
			if (taken(groups, change.parent, name)) return { snapshot, refused: nameRefusal(name) };
			const group: GroupItem = {
				groupId: change.groupId,
				name,
				depth: 0,
				path: [],
				papers: 0,
				...(change.parent === undefined ? {} : { parentId: change.parent })
			};
			return { snapshot: { ...snapshot, groups: rebuilt([...groups, group], snapshot.papers) } };
		}
		case 'renameGroup': {
			const name = change.name.trim();
			const group = groups.find((g) => g.groupId === change.groupId);
			if (!group) return { snapshot, refused: 'There is no such group.' };
			if (taken(groups, group.parentId, name, group.groupId))
				return { snapshot, refused: nameRefusal(name) };
			const renamed = groups.map((g) => (g === group ? { ...g, name } : g));
			return { snapshot: { ...snapshot, groups: rebuilt(renamed, snapshot.papers) } };
		}
		case 'moveGroup': {
			const group = groups.find((g) => g.groupId === change.groupId);
			if (!group) return { snapshot, refused: 'There is no such group.' };
			if (change.parent !== undefined && subgroups(groups, group.groupId).has(change.parent))
				return { snapshot, refused: "A group can't move below itself." };
			const { parentId: _old, ...rest } = group;
			const moved = change.parent === undefined ? rest : { ...rest, parentId: change.parent };
			const others = groups.filter((g) => g !== group);
			const siblings = others.filter((g) => g.parentId === change.parent);
			const before = siblings[change.position];
			const at = before ? others.indexOf(before) : others.length;
			const reordered = [...others.slice(0, at), moved, ...others.slice(at)];
			return { snapshot: { ...snapshot, groups: rebuilt(reordered, snapshot.papers) } };
		}
		case 'deleteGroup': {
			const gone = subgroups(groups, change.groupId);
			const papers = snapshot.papers.flatMap((synced) => {
				const entry = synced.paper.entry;
				if (!entry?.groups.some((g) => gone.has(g))) return [synced];
				const left = { ...entry, groups: entry.groups.filter((g) => !gone.has(g)) };
				return holdsAnything(left) ? [{ ...synced, paper: { ...synced.paper, entry: left } }] : [];
			});
			const kept = groups.filter((g) => !gone.has(g.groupId));
			return { snapshot: { ...snapshot, papers, groups: rebuilt(kept, papers) } };
		}
		case 'importPdf':
		case 'linkPdf':
			return withEntry(snapshot, change.paperId, (e) => ({ ...e, hasPdf: true }));
		case 'removePdf':
			return withEntry(snapshot, change.paperId, (e) => ({ ...e, hasPdf: false }));
	}
}

export function replay(snapshot: Snapshot, changes: Queued[]): Snapshot {
	return changes.reduce((state, change) => applyChange(state, change).snapshot, snapshot);
}

const factorValue = (paper: PaperItem, factor: string) =>
	paper.score.components.find((c) => c.factor === factor)?.value ?? 0;

const wordsOf = (text: string) =>
	text
		.toLowerCase()
		.split(/[^\p{L}\p{N}]+/u)
		.filter(Boolean);

function matchesSearch(paper: PaperItem, words: string[]): boolean {
	const known = wordsOf([paper.title, paper.abstract, ...paper.authors].join(' '));
	return words.every((word) => known.some((w) => w.startsWith(word)));
}

// As Citadel.Domain.TextMatch.
export function matchScore(words: string[], title: string, authors: string[]): number {
	if (words.length === 0) return 0;
	const inTitle = wordsOf(title);
	const byAuthors = wordsOf(authors.join(' '));
	const wordScore = (word: string) =>
		inTitle.includes(word)
			? 1
			: inTitle.some((w) => w.startsWith(word))
				? 0.75
				: byAuthors.includes(word)
					? 0.8
					: byAuthors.some((w) => w.startsWith(word))
						? 0.6
						: 0.25;
	const inOrder = inTitle.some(
		(_, start) =>
			start + words.length <= inTitle.length &&
			words.every((word, i) => inTitle[start + i]!.startsWith(word))
	);
	const mean = words.map(wordScore).reduce((a, b) => a + b, 0) / words.length;
	return 0.8 * mean + (inOrder ? 0.2 : 0);
}

function filtered(snapshot: Snapshot, filters: Filters): PaperItem[] {
	const words = wordsOf(filters.q ?? '');
	const scored = (paper: PaperItem): PaperItem =>
		filters.q === undefined
			? paper
			: {
					...paper,
					score: { ...paper.score, textMatch: matchScore(words, paper.title, paper.authors) }
				};
	const inGroups =
		filters.group === undefined ? undefined : subgroups(snapshot.groups, filters.group);
	const venue = filters.venue?.toLowerCase();
	return snapshot.papers
		.map((synced) => synced.paper)
		.filter(
			(paper) =>
				(filters.shelf !== 'reading-list' || paper.entry?.status === 'toRead') &&
				(filters.shelf !== 'read' || paper.entry?.status === 'haveRead') &&
				(!filters.starred || paper.entry?.starred) &&
				(!inGroups || paper.entry?.groups.some((g) => inGroups.has(g))) &&
				(!filters.from || paper.publishedOn >= filters.from) &&
				(!filters.to || paper.publishedOn <= filters.to) &&
				(!venue || paper.venueKey?.toLowerCase() === venue) &&
				matchesSearch(paper, words)
		)
		.map(scored);
}

const sortKeys: Partial<
	Record<NonNullable<Filters['sort']>, (paper: PaperItem) => number | string>
> = {
	text: (p) => p.score.textMatch ?? 0,
	recency: (p) => p.publishedOn,
	citations: (p) => factorValue(p, 'citations'),
	authors: (p) => factorValue(p, 'authorReputation'),
	venue: (p) => factorValue(p, 'venueTier')
};

export function listPage(snapshot: Snapshot, filters: Filters, page = 1): PaperPage {
	const key = sortKeys[sortOf(filters)] ?? ((paper) => paper.score.total);
	const direction = filters.dir === 'asc' ? 1 : -1;
	const papers = filtered(snapshot, filters).sort((a, b) => {
		const [x, y] = [key(a), key(b)];
		return x < y ? -direction : x > y ? direction : 0;
	});
	return {
		total: papers.length,
		pageSize,
		papers: papers.slice((page - 1) * pageSize, page * pageSize)
	};
}

export function pulled(snapshot: Snapshot, answer: SyncChanges, whole: boolean): Snapshot {
	const replaced = new Set([...answer.removed, ...answer.papers.map((p) => p.paper.paperId)]);
	const kept = whole ? [] : snapshot.papers.filter((p) => !replaced.has(p.paper.paperId));
	return {
		revision: answer.revision,
		papers: [...kept, ...answer.papers],
		groups: answer.groups
	};
}

export function venueSuggestions(snapshot: Snapshot, query: string): VenueSuggestion[] {
	const wanted = query.toLowerCase();
	const found = new Map<string, VenueSuggestion>();
	for (const { paper } of snapshot.papers) {
		const venue = paper.venueKey;
		if (!venue || !`${venue} ${paper.venue ?? ''}`.toLowerCase().includes(wanted)) continue;
		const known = found.get(venue);
		found.set(venue, {
			venue,
			papers: (known?.papers ?? 0) + 1,
			...(paper.venue ? { example: paper.venue } : {})
		});
	}
	return [...found.values()].sort((a, b) => b.papers - a.papers);
}

export const temporaryGroupId = ({ groups }: Snapshot): number =>
	Math.min(0, ...groups.map((g) => g.groupId)) - 1;

export function withRealIds(changes: Queued[], ids: Map<number, number>): Queued[] {
	const real = (id: number) => ids.get(id) ?? id;
	return changes.map((change) => {
		const parent =
			'parent' in change && change.parent !== undefined ? { parent: real(change.parent) } : {};
		const group = 'groupId' in change ? { groupId: real(change.groupId) } : {};
		return { ...change, ...group, ...parent } as Queued;
	});
}
