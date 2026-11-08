// The apps' library: the last pull plus the changes not yet sent, kept on the device. Changes apply
// here at once and go to the server when there is one, which then has the last word.
import {
	deleteApiPapersPaperIdPdf,
	getApiSync,
	postApiSync,
	putApiPapersPaperIdPdf
} from '#lib/api/generated/client.ts';
import type { Change } from '#lib/api/generated/model/index.ts';
import { Unreachable } from '#lib/app.ts';
import { reportError } from '#lib/report.ts';
import { readJson, removePartialFiles, writeJson } from './files.ts';
import {
	applyChange,
	emptySnapshot,
	pulled,
	replay,
	withRealIds,
	type Applied,
	type Queued,
	type Snapshot
} from './model.ts';
import { dropPdf, keepPdfs, loadPdfs, pdfToUpload, pdfUploaded } from './pdfs.ts';

// Raised when what is stored changes shape, so that a new version of the app pulls it anew.
const format = 1;
type Stored = Snapshot & { format: number; wholeAt?: number };

const libraryFile = 'library.json';
const queueFile = 'queue.json';

// Scores and metadata change without the library changing, so all of it comes again now and then.
const wholePullEvery = 24 * 60 * 60 * 1000;
const sendDelay = 800;
const retryEvery = 30 * 1000;

export const syncState = $state({
	trouble: undefined as 'offline' | 'failing' | undefined,
	waiting: 0,
	refused: [] as string[]
});

// What the rest of the app does about a sync; the sync itself knows nothing of pages.
export const on = {
	libraryChanged: (): void => {},
	newGroups: async (_ids: Map<number, number>): Promise<void> => {}
};

// The first time on a device, what it takes for there to be a library at all.
let firstPull: Promise<void> | undefined;

let base: Stored = { ...emptySnapshot, format };
let queue: Queued[] = [];
let shown: Snapshot = emptySnapshot;

const linkedPdfs = () => queue.flatMap((item) => (item.change === 'linkPdf' ? [item.paperId] : []));

function setQueue(next: Queued[]): Promise<void> {
	queue = next;
	syncState.waiting = next.length;
	return writeJson(queueFile, next);
}

// What the server accepted stays in view whatever becomes of the pull that should bring it.
async function accepted(changes: Queued[]) {
	base = { ...base, ...replay(base, changes) };
	await writeJson(libraryFile, base);
}

async function load() {
	const stored = await readJson<Stored>(libraryFile);
	if (stored?.format === format) base = stored;
	queue = (await readJson<Queued[]>(queueFile)) ?? [];
	await removePartialFiles();
	await loadPdfs(linkedPdfs());
	shown = replay(base, queue);
	syncState.waiting = queue.length;

	addEventListener('online', syncNow);
	document.addEventListener('visibilitychange', () => {
		if (document.visibilityState === 'visible') syncNow();
	});
	setInterval(() => {
		if (syncState.trouble || queue.length > 0) syncNow();
	}, retryEvery);

	if (base.wholeAt === undefined) firstPull = syncNow();
	else syncNow();
}

let loaded: Promise<void> | undefined;

function ready(): Promise<void> {
	loaded ??= load().catch((error) => {
		loaded = undefined;
		throw error;
	});
	return loaded;
}

const isPdfChange = (item: Queued): item is Extract<Queued, { change: 'linkPdf' | 'removePdf' }> =>
	item.change === 'linkPdf' || item.change === 'removePdf';

// Answers whether the server took it. A server failure is thrown, to try again later.
async function sendPdfChange(item: Extract<Queued, { change: 'linkPdf' | 'removePdf' }>) {
	if (item.change === 'removePdf') {
		const answer = await deleteApiPapersPaperIdPdf(item.paperId);
		if (answer.status >= 500) throw new Error(`Removal failed with ${answer.status}`);
		return answer.status === 200;
	}
	const file = await pdfToUpload(item.paperId);
	if (!file) return false;
	const answer = await putApiPapersPaperIdPdf(item.paperId, file);
	if (answer.status >= 500) throw new Error(`Upload failed with ${answer.status}`);
	pdfUploaded(item.paperId);
	const refusal =
		answer.status !== 200
			? 'A PDF could not be uploaded.'
			: answer.data.outcome === 'refused'
				? answer.data.reason
				: undefined;
	if (refusal === undefined) return true;
	syncState.refused.push(refusal);
	await dropPdf(item.paperId);
	return false;
}

async function push() {
	while (queue[0]) {
		const first = queue[0];
		if (isPdfChange(first)) {
			if (await sendPdfChange(first)) await accepted([first]);
			await setQueue(queue.slice(1));
			continue;
		}
		const until = queue.findIndex(isPdfChange);
		const changes = queue.slice(0, until < 0 ? undefined : until) as Change[];
		const answer = await postApiSync({ changes });
		if (answer.status !== 200) throw new Error(`Sending failed with ${answer.status}`);
		const { results, newGroups } = answer.data;
		for (const result of results) {
			if (result.outcome === 'refused') syncState.refused.push(result.reason);
		}
		const ids = new Map(newGroups.map((g) => [g.temporary, g.groupId]));
		await accepted(
			withRealIds(
				changes.filter((_, index) => results[index]?.outcome === 'applied'),
				ids
			)
		);
		await setQueue(withRealIds(queue.slice(changes.length), ids));
		if (ids.size > 0) {
			shown = replay(base, queue);
			await on.newGroups(ids);
		}
	}
}

async function pull() {
	const whole = Date.now() - (base.wholeAt ?? 0) > wholePullEvery;
	const answer = await getApiSync({ since: whole ? 0 : base.revision });
	if (answer.status !== 200) throw new Error(`Pulling failed with ${answer.status}`);
	const next: Stored = {
		...pulled(base, answer.data, whole),
		format,
		...(whole ? { wholeAt: Date.now() } : base.wholeAt ? { wholeAt: base.wholeAt } : {})
	};
	if (JSON.stringify(next) !== JSON.stringify(base)) {
		base = next;
		await writeJson(libraryFile, base);
	}
	const before = JSON.stringify(shown);
	shown = replay(base, queue);
	if (JSON.stringify(shown) !== before) on.libraryChanged();
}

async function run() {
	try {
		await push();
		await pull();
		syncState.trouble = undefined;
		keepPdfs(base.papers);
	} catch (error) {
		console.warn('Sync failed', error);
		const offline = error instanceof Unreachable;
		syncState.trouble = offline ? 'offline' : 'failing';
		if (!offline) reportError(error);
	}
}

let syncing: Promise<void> | undefined;
let again: Promise<void> | undefined;

// A sync under way may be past what is being asked for, so another follows, for all who ask.
function syncNow(): Promise<void> {
	if (!syncing) {
		syncing = run().finally(() => (syncing = undefined));
		return syncing;
	}
	again ??= syncing.then(() => {
		again = undefined;
		return syncNow();
	});
	return again;
}

export async function refresh(): Promise<void> {
	await ready();
	await syncNow();
}

export async function current(): Promise<Snapshot> {
	await ready();
	return shown;
}

export async function currentOncePulled(): Promise<Snapshot> {
	await ready();
	await firstPull;
	return shown;
}

let sendTimer: ReturnType<typeof setTimeout> | undefined;

// Made from the library as it is at that moment, as a change can depend on it.
export async function apply(make: (library: Snapshot) => Queued): Promise<Applied> {
	await ready();
	const change = make(shown);
	const result = applyChange(shown, change);
	if (result.refused) return result;
	shown = result.snapshot;
	await setQueue([...queue, change]);
	clearTimeout(sendTimer);
	sendTimer = setTimeout(syncNow, sendDelay);
	return result;
}
