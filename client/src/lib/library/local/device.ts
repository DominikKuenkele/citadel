import { goto, invalidate } from '$app/navigation';
import type { EntryOutcome, GroupsOutcome, PaperPage } from '#lib/api/generated/model/index.ts';
import type { Library } from '../types.ts';
import { listPage, temporaryGroupId, venueSuggestions, type Queued } from './model.ts';
import { readJson, removeAllFiles, writeJson } from './files.ts';
import { dropPdf, openPdf, storePdf } from './pdfs.ts';
import { apply, current, currentOncePulled, on, refresh } from './sync.svelte.ts';

const loads = ['app:groups', 'app:library'];
const ownerFile = 'owner.json';

on.libraryChanged = () => {
	for (const load of loads) invalidate(load);
};

// The list may be showing a group that has only now got its real id. Its new address and the
// groups that hold that id arrive as one, so that neither is ever there without the other.
on.newGroups = async (ids) => {
	const url = new URL(location.href);
	const real = ids.get(Number(url.searchParams.get('group')));
	if (real === undefined) return on.libraryChanged();
	url.searchParams.set('group', String(real));
	await goto(url, { replace: true, reset: false, invalidate: loads });
};

async function entryChange(change: Queued): Promise<EntryOutcome> {
	const { refused, entry } = await apply(() => change);
	if (refused) return { outcome: 'refused', reason: refused };
	return entry ? { outcome: 'changed', entry } : { outcome: 'left' };
}

async function groupsChange(make: Parameters<typeof apply>[0]): Promise<GroupsOutcome> {
	const { refused, snapshot } = await apply(make);
	if (refused) return { outcome: 'refused', reason: refused };
	return { outcome: 'changed', groups: snapshot.groups };
}

export const device: Library = {
	// Search here only finds, without ranking what it finds.
	sorts: ['total', 'recency', 'citations', 'authors', 'venue'],
	// Vectors and the PDFs' text stay on the server.
	matchings: ['words'],
	libraryPage: async (filters, page): Promise<PaperPage> =>
		listPage(await currentOncePulled(), filters, page),
	groups: async () => (await current()).groups,
	venues: async (query) => venueSuggestions(await current(), query),
	setStar: (paperId, starred) => entryChange({ change: 'setStar', paperId, starred }),
	setStatus: (paperId, status) => entryChange({ change: 'setStatus', paperId, status }),
	joinGroup: (paperId, groupId) => entryChange({ change: 'joinGroup', paperId, groupId }),
	leaveGroup: (paperId, groupId) => entryChange({ change: 'leaveGroup', paperId, groupId }),
	createGroup: (name, parent) =>
		groupsChange((library) => ({
			change: 'createGroup',
			groupId: temporaryGroupId(library),
			name,
			parent
		})),
	renameGroup: (groupId, name) => groupsChange(() => ({ change: 'renameGroup', groupId, name })),
	moveGroup: (groupId, parent, position) =>
		groupsChange(() => ({ change: 'moveGroup', groupId, parent, position })),
	deleteGroup: (groupId) => groupsChange(() => ({ change: 'deleteGroup', groupId })),
	importPdf: (paperId) => entryChange({ change: 'importPdf', paperId }),
	async linkPdf(paperId, file) {
		await storePdf(paperId, file);
		return entryChange({ change: 'linkPdf', paperId });
	},
	async removePdf(paperId) {
		await dropPdf(paperId);
		return entryChange({ change: 'removePdf', paperId });
	},
	async openPdf(paperId) {
		const synced = (await current()).papers.find((p) => p.paper.paperId === paperId);
		await openPdf(paperId, synced?.paper.title);
	},
	refresh,
	// Before any of it is loaded, as sign-in reloads the app. Who kept it is known since this
	// came, and a library from before is taken to be the same account's.
	async signedInAs(user) {
		const owner = await readJson<string>(ownerFile);
		if (owner !== undefined && owner !== user) await removeAllFiles();
		await writeJson(ownerFile, user);
	}
};
