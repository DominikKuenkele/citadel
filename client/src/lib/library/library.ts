// Everything the pages do with the library goes through here: the apps keep it on the device,
// the web asks the API.
import { error } from '@sveltejs/kit';
import {
	deleteApiGroupsGroupId,
	deleteApiPapersPaperIdGroupsGroupId,
	deleteApiPapersPaperIdPdf,
	getGetApiPapersPaperIdPdfUrl,
	getApiGroups,
	getApiPapers,
	getApiTopics,
	postApiGroups,
	postApiPapersPaperIdPdfImport,
	putApiGroupsGroupIdName,
	putApiGroupsGroupIdPlace,
	putApiPapersPaperIdGroupsGroupId,
	putApiPapersPaperIdPdf,
	putApiPapersPaperIdStar,
	putApiPapersPaperIdStatus
} from '#lib/api/generated/client.ts';
import type {
	EntryOutcome,
	GroupItem,
	GroupsOutcome,
	LibraryEntry,
	PaperPage,
	ReadStatus,
	TopicItem
} from '#lib/api/generated/model/index.ts';
import { ok } from '#lib/api/ok.ts';
import { isApp } from '#lib/app.ts';
import * as device from '#lib/library/local/sync.svelte.ts';
import { apiParams, type Filters } from '#lib/papers.ts';

export async function libraryPage(filters: Filters, page?: number): Promise<PaperPage> {
	if (isApp) return device.listed(filters, page);
	const params = apiParams(filters, 'library');
	const response = await getApiPapers(page ? { ...params, page } : params);
	if (response.status !== 200) error(response.status, 'The library could not be loaded.');
	return response.data;
}

export async function groups(): Promise<GroupItem[]> {
	if (isApp) return device.groups();
	return (await getApiGroups()).data;
}

// A topic ranks papers on the server, so the apps' library goes without.
export async function topics(): Promise<TopicItem[]> {
	return isApp ? [] : (await getApiTopics()).data;
}

const heldEntry = (outcome: EntryOutcome) =>
	outcome.outcome === 'changed' ? outcome.entry : undefined;

export async function setStar(
	paperId: number,
	starred: boolean
): Promise<LibraryEntry | undefined> {
	if (isApp) return heldEntry(await device.entryChange({ change: 'setStar', paperId, starred }));
	return ok(await putApiPapersPaperIdStar(paperId, { starred })).entry;
}

export async function setStatus(
	paperId: number,
	status: ReadStatus | undefined
): Promise<LibraryEntry | undefined> {
	if (isApp) return heldEntry(await device.entryChange({ change: 'setStatus', paperId, status }));
	return ok(await putApiPapersPaperIdStatus(paperId, { status })).entry;
}

export async function joinGroup(paperId: number, groupId: number): Promise<EntryOutcome> {
	if (isApp) return device.entryChange({ change: 'joinGroup', paperId, groupId });
	return ok(await putApiPapersPaperIdGroupsGroupId(paperId, groupId));
}

export async function leaveGroup(paperId: number, groupId: number): Promise<EntryOutcome> {
	if (isApp) return device.entryChange({ change: 'leaveGroup', paperId, groupId });
	return ok(await deleteApiPapersPaperIdGroupsGroupId(paperId, groupId));
}

export async function createGroup(
	name: string,
	parent: number | undefined
): Promise<GroupsOutcome> {
	if (isApp) return device.newGroup(name, parent);
	return ok(await postApiGroups({ name, parent }));
}

export async function renameGroup(groupId: number, name: string): Promise<GroupsOutcome> {
	if (isApp) return device.groupsChange({ change: 'renameGroup', groupId, name });
	return ok(await putApiGroupsGroupIdName(groupId, { name }));
}

export async function moveGroup(
	groupId: number,
	parent: number | undefined,
	position: number
): Promise<GroupsOutcome> {
	if (isApp) return device.groupsChange({ change: 'moveGroup', groupId, parent, position });
	return ok(await putApiGroupsGroupIdPlace(groupId, { parent, position }));
}

export async function deleteGroup(groupId: number): Promise<GroupsOutcome> {
	if (isApp) return device.groupsChange({ change: 'deleteGroup', groupId });
	return ok(await deleteApiGroupsGroupId(groupId));
}

export async function importPdf(paperId: number): Promise<EntryOutcome> {
	if (isApp) return device.entryChange({ change: 'importPdf', paperId });
	return ok(await postApiPapersPaperIdPdfImport(paperId));
}

export async function linkPdf(paperId: number, file: File): Promise<EntryOutcome> {
	if (isApp) return device.linkPdf(paperId, file);
	return ok(await putApiPapersPaperIdPdf(paperId, file));
}

export async function removePdf(paperId: number): Promise<LibraryEntry | undefined> {
	if (isApp) return heldEntry(await device.removePdf(paperId));
	return ok(await deleteApiPapersPaperIdPdf(paperId)).entry;
}

export function openPdf(paperId: number): void {
	if (isApp) device.openPdf(paperId);
	else window.open(getGetApiPapersPaperIdPdfUrl(paperId), '_blank', 'noopener');
}
