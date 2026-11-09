import {
	deleteApiGroupsGroupId,
	deleteApiPapersPaperIdGroupsGroupId,
	deleteApiPapersPaperIdPdf,
	getApiGroups,
	getApiPapers,
	getApiVenues,
	getGetApiPapersPaperIdPdfUrl,
	postApiGroups,
	postApiPapersPaperIdPdfImport,
	putApiGroupsGroupIdName,
	putApiGroupsGroupIdPlace,
	putApiPapersPaperIdGroupsGroupId,
	putApiPapersPaperIdPdf,
	putApiPapersPaperIdStar,
	putApiPapersPaperIdStatus
} from '#lib/api/generated/client.ts';
import { loaded, ok } from '#lib/api/ok.ts';
import { apiParams } from '#lib/papers.ts';
import type { Library } from './types.ts';

export const api: Library = {
	sorts: ['total', 'text', 'recency', 'citations', 'authors', 'venue'],
	matchings: ['words', 'meaning', 'fulltext'],
	async libraryPage(filters, page) {
		const params = apiParams(filters, 'library');
		return loaded(await getApiPapers(page ? { ...params, page } : params));
	},
	groups: async () => loaded(await getApiGroups()),
	venues: async (q) => loaded(await getApiVenues({ q })),
	setStar: async (paperId, starred) => ok(await putApiPapersPaperIdStar(paperId, { starred })),
	setStatus: async (paperId, status) => ok(await putApiPapersPaperIdStatus(paperId, { status })),
	joinGroup: async (paperId, groupId) =>
		ok(await putApiPapersPaperIdGroupsGroupId(paperId, groupId)),
	leaveGroup: async (paperId, groupId) =>
		ok(await deleteApiPapersPaperIdGroupsGroupId(paperId, groupId)),
	createGroup: async (name, parent) => ok(await postApiGroups({ name, parent })),
	renameGroup: async (groupId, name) => ok(await putApiGroupsGroupIdName(groupId, { name })),
	moveGroup: async (groupId, parent, position) =>
		ok(await putApiGroupsGroupIdPlace(groupId, { parent, position })),
	deleteGroup: async (groupId) => ok(await deleteApiGroupsGroupId(groupId)),
	importPdf: async (paperId) => ok(await postApiPapersPaperIdPdfImport(paperId)),
	linkPdf: async (paperId, file) => ok(await putApiPapersPaperIdPdf(paperId, file)),
	removePdf: async (paperId) => ok(await deleteApiPapersPaperIdPdf(paperId)),
	openPdf(paperId) {
		window.open(getGetApiPapersPaperIdPdfUrl(paperId), '_blank', 'noopener');
	},
	async refresh() {},
	async signedInAs() {}
};
