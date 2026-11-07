// The apps' library: the last pull plus the changes not yet sent, kept on the device. Changes apply
// here at once and go to the server when there is one, which then has the last word.
import { goto, invalidateAll } from '$app/navigation';
import {
	deleteApiPapersPaperIdPdf,
	getApiSync,
	postApiSync,
	putApiPapersPaperIdPdf
} from '#lib/api/generated/client.ts';
import type {
	Change,
	EntryOutcome,
	GroupItem,
	GroupsOutcome,
	PaperPage
} from '#lib/api/generated/model/index.ts';
import { readBytes, readingCopy, readJson, removeFile, writeBytes, writeJson } from './files.ts';
import {
	applyChange,
	emptySnapshot,
	listPage,
	pulled,
	replay,
	temporaryGroupId,
	withRealIds,
	type Applied,
	type Queued,
	type Snapshot
} from './model.ts';
import type { Filters } from '#lib/papers.ts';

type Stored = Snapshot & { wholeAt?: number };

const libraryFile = 'library.json';
const queueFile = 'queue.json';
const pdfsFile = 'pdfs.json';
const pdfFile = (paperId: number) => `paper-${paperId}.pdf`;

// Scores and metadata change without the library changing, so all of it comes again now and then.
const wholePullEvery = 24 * 60 * 60 * 1000;
const sendDelay = 800;
const retryEvery = 30 * 1000;

export const syncState = $state({ offline: false, waiting: 0, refused: [] as string[] });

let base: Stored = emptySnapshot;
let queue: Queued[] = [];
let shown: Snapshot = emptySnapshot;
// The version of each PDF on the device.
let pdfs: Record<string, string> = {};

function setQueue(next: Queued[]): Promise<void> {
	queue = next;
	syncState.waiting = next.length;
	return writeJson(queueFile, next);
}

let loaded: Promise<void> | undefined;
const ready = () => (loaded ??= load());

async function load() {
	base = (await readJson<Stored>(libraryFile)) ?? emptySnapshot;
	queue = (await readJson<Queued[]>(queueFile)) ?? [];
	pdfs = (await readJson<typeof pdfs>(pdfsFile)) ?? {};
	shown = replay(base, queue);
	syncState.waiting = queue.length;

	addEventListener('online', syncNow);
	document.addEventListener('visibilitychange', () => {
		if (document.visibilityState === 'visible') syncNow();
	});
	setInterval(() => {
		if (syncState.offline || queue.length > 0) syncNow();
	}, retryEvery);

	const first = syncNow();
	if (base.wholeAt === undefined) await first;
}

async function sendPdfChange(item: Extract<Queued, { paperId: number }>) {
	if (item.change === 'linkPdf') {
		const content = await readBytes(pdfFile(item.paperId));
		if (!content) return;
		const file = new Blob([content as BlobPart], { type: 'application/pdf' });
		const answer = await putApiPapersPaperIdPdf(item.paperId, file);
		if (answer.status >= 500) throw new Error(`Upload failed with ${answer.status}`);
		if (answer.status !== 200) syncState.refused.push('A PDF could not be uploaded.');
		else if (answer.data.outcome === 'refused') syncState.refused.push(answer.data.reason);
	} else {
		const answer = await deleteApiPapersPaperIdPdf(item.paperId);
		if (answer.status >= 500) throw new Error(`Removal failed with ${answer.status}`);
	}
}

const isPdfChange = (item: Queued): item is Extract<Queued, { change: 'linkPdf' | 'removePdf' }> =>
	item.change === 'linkPdf' || item.change === 'removePdf';

// The list may be showing a group that has only now got its real id.
async function leaveTemporaryGroup(ids: Map<number, number>) {
	const url = new URL(location.href);
	const real = ids.get(Number(url.searchParams.get('group')));
	if (real === undefined) return;
	url.searchParams.set('group', String(real));
	await goto(url, { replaceState: true });
}

async function push() {
	while (queue[0]) {
		const first = queue[0];
		if (isPdfChange(first)) {
			await sendPdfChange(first);
			await setQueue(queue.slice(1));
			continue;
		}
		const until = queue.findIndex(isPdfChange);
		const changes = queue.slice(0, until < 0 ? undefined : until) as Change[];
		const answer = await postApiSync({ changes });
		if (answer.status !== 200) throw new Error(`Sending failed with ${answer.status}`);
		for (const result of answer.data.results) {
			if (result.outcome === 'refused') syncState.refused.push(result.reason);
		}
		const ids = new Map(answer.data.newGroups.map((g) => [g.temporary, g.groupId]));
		await setQueue(withRealIds(queue.slice(changes.length), ids));
		await leaveTemporaryGroup(ids);
	}
}

async function pull() {
	const whole = Date.now() - (base.wholeAt ?? 0) > wholePullEvery;
	const answer = await getApiSync({ since: whole ? 0 : base.revision });
	if (answer.status !== 200) throw new Error(`Pulling failed with ${answer.status}`);
	base = { ...pulled(base, answer.data, whole), wholeAt: whole ? Date.now() : base.wholeAt };
	await writeJson(libraryFile, base);
	const before = JSON.stringify(shown);
	shown = replay(base, queue);
	if (location.pathname.startsWith('/library') && JSON.stringify(shown) !== before)
		await invalidateAll();
}

let fetchingPdfs = false;

// Keeps a copy of every PDF of the library, and of none other.
async function keepPdfs() {
	if (fetchingPdfs) return;
	fetchingPdfs = true;
	try {
		for (const { paper, pdf } of base.papers) {
			if (!pdf || pdfs[paper.paperId] === pdf) continue;
			const response = await fetch(`/api/papers/${paper.paperId}/pdf`);
			if (!response.ok) continue;
			await writeBytes(pdfFile(paper.paperId), new Uint8Array(await response.arrayBuffer()));
			pdfs = { ...pdfs, [paper.paperId]: pdf };
			await writeJson(pdfsFile, pdfs);
		}
		const held = new Set(base.papers.filter((p) => p.pdf).map((p) => p.paper.paperId));
		for (const item of queue) if (item.change === 'linkPdf') held.add(item.paperId);
		for (const paperId of Object.keys(pdfs).map(Number)) {
			if (held.has(paperId)) continue;
			await removeFile(pdfFile(paperId));
			const { [paperId]: _gone, ...rest } = pdfs;
			pdfs = rest;
			await writeJson(pdfsFile, pdfs);
		}
	} catch {
		// Offline again; the next sync goes on from here.
	} finally {
		fetchingPdfs = false;
	}
}

let syncing: Promise<void> | undefined;
let wanted = false;

async function run() {
	try {
		await push();
		await pull();
		syncState.offline = false;
		keepPdfs();
	} catch (error) {
		console.warn('Sync failed', error);
		syncState.offline = true;
	}
}

function syncNow(): Promise<void> {
	if (syncing) {
		wanted = true;
		return syncing;
	}
	syncing = run().finally(() => {
		syncing = undefined;
		if (wanted) {
			wanted = false;
			syncNow();
		}
	});
	return syncing;
}

let sendTimer: ReturnType<typeof setTimeout> | undefined;

async function applied(change: Queued): Promise<Applied> {
	await ready();
	const result = applyChange(shown, change);
	if (result.refused) return result;
	shown = result.snapshot;
	await setQueue([...queue, change]);
	clearTimeout(sendTimer);
	sendTimer = setTimeout(syncNow, sendDelay);
	return result;
}

export async function listed(filters: Filters, page?: number): Promise<PaperPage> {
	await ready();
	return listPage(shown, filters, page);
}

export async function groups(): Promise<GroupItem[]> {
	await ready();
	return shown.groups;
}

export async function entryChange(change: Queued): Promise<EntryOutcome> {
	const { refused, entry } = await applied(change);
	if (refused) return { outcome: 'refused', reason: refused };
	return entry ? { outcome: 'changed', entry } : { outcome: 'left' };
}

export async function groupsChange(change: Queued): Promise<GroupsOutcome> {
	const { refused } = await applied(change);
	if (refused) return { outcome: 'refused', reason: refused };
	return { outcome: 'changed', groups: shown.groups };
}

export async function newGroup(name: string, parent: number | undefined): Promise<GroupsOutcome> {
	await ready();
	const groupId = temporaryGroupId(shown);
	return groupsChange({ change: 'createGroup', groupId, name, parent });
}

export async function linkPdf(paperId: number, file: File): Promise<EntryOutcome> {
	await writeBytes(pdfFile(paperId), new Uint8Array(await file.arrayBuffer()));
	return entryChange({ change: 'linkPdf', paperId });
}

export async function removePdf(paperId: number): Promise<EntryOutcome> {
	await removeFile(pdfFile(paperId));
	const { [paperId]: _gone, ...rest } = pdfs;
	pdfs = rest;
	await writeJson(pdfsFile, pdfs);
	return entryChange({ change: 'removePdf', paperId });
}

declare global {
	interface Window {
		citadelAndroid?: { openPdf: (path: string) => void };
	}
}

export async function openPdf(paperId: number): Promise<void> {
	const title = shown.papers.find((p) => p.paper.paperId === paperId)?.paper.title;
	const path = await readingCopy(pdfFile(paperId), title ?? pdfFile(paperId));
	if (!path) {
		alert("This PDF isn't on the device yet.");
		return;
	}
	if (window.citadelAndroid) {
		window.citadelAndroid.openPdf(path);
		return;
	}
	const { openPath } = await import('@tauri-apps/plugin-opener');
	await openPath(path);
}
