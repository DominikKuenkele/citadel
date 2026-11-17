import { getGetApiPapersPaperIdPdfUrl } from '#lib/api/generated/client.ts';
import type { SyncedPaper } from '#lib/api/generated/model/index.ts';
import { Unreachable } from '#lib/app.ts';
import { showToast } from '#lib/ui/toast.svelte.ts';
import { readBytes, readingCopy, readJson, removeFile, writeBytes, writeJson } from './files.ts';

const versionsFile = 'pdfs.json';
const fileOf = (paperId: number) => `paper-${paperId}.pdf`;

let versions: Record<string, string> = {};
// Linked here and not uploaded yet, so that what the server has must not replace them.
const linked = new Set<number>();

export const pdfState = $state({
	// PDFs the device should hold.
	wanted: 0,
	missing: [] as { paperId: number; title: string }[],
	downloading: undefined as number | undefined,
	// The server didn't hand them out at the last try.
	failed: [] as number[]
});

let papers: SyncedPaper[] = [];

const onDevice = (paperId: number) => paperId in versions || linked.has(paperId);

function track() {
	const withPdf = papers.filter((p) => p.pdf);
	pdfState.wanted = new Set([...withPdf.map((p) => p.paper.paperId), ...linked]).size;
	pdfState.missing = withPdf
		.filter(({ paper, pdf }) => versions[paper.paperId] !== pdf && !linked.has(paper.paperId))
		.map(({ paper }) => ({ paperId: paper.paperId, title: paper.title }));
	pdfState.failed = pdfState.failed.filter((id) => pdfState.missing.some((m) => m.paperId === id));
}

// With the library as stored, so that what is missing shows before any sync, or without one.
export async function loadPdfs(stored: SyncedPaper[], stillToUpload: number[]): Promise<void> {
	versions = (await readJson<typeof versions>(versionsFile)) ?? {};
	for (const paperId of stillToUpload) linked.add(paperId);
	papers = stored;
	track();
}

export function pdfUploaded(paperId: number): void {
	linked.delete(paperId);
}

export async function dropPdf(paperId: number): Promise<void> {
	linked.delete(paperId);
	await removeFile(fileOf(paperId));
	const { [paperId]: _gone, ...rest } = versions;
	versions = rest;
	await writeJson(versionsFile, versions);
	track();
}

const downloads = new Map<number, Promise<boolean>>();

// One at a time per paper, as the sync and opening it can ask for the same one at once.
function download(paperId: number, version: string): Promise<boolean> {
	let running = downloads.get(paperId);
	if (!running) {
		running = fetchPdf(paperId, version).finally(() => {
			downloads.delete(paperId);
			if (pdfState.downloading === paperId) pdfState.downloading = undefined;
		});
		downloads.set(paperId, running);
	}
	return running;
}

async function fetchPdf(paperId: number, version: string): Promise<boolean> {
	pdfState.downloading = paperId;
	const response = await fetch(getGetApiPapersPaperIdPdfUrl(paperId));
	if (!response.ok) {
		if (!pdfState.failed.includes(paperId)) pdfState.failed.push(paperId);
		return false;
	}
	const content = new Uint8Array(await response.arrayBuffer());
	// One can be linked while its download runs.
	if (linked.has(paperId)) return true;
	await writeBytes(fileOf(paperId), content);
	versions = { ...versions, [paperId]: version };
	await writeJson(versionsFile, versions);
	track();
	return true;
}

let keeping = false;

export async function keepPdfs(synced: SyncedPaper[]): Promise<void> {
	papers = synced;
	track();
	if (keeping) return;
	keeping = true;
	try {
		for (const { paper, pdf } of synced) {
			if (!pdf || versions[paper.paperId] === pdf || linked.has(paper.paperId)) continue;
			await download(paper.paperId, pdf);
		}
		const held = new Set(synced.filter((p) => p.pdf).map((p) => p.paper.paperId));
		for (const paperId of linked) held.add(paperId);
		for (const paperId of Object.keys(versions).map(Number)) {
			if (!held.has(paperId)) await dropPdf(paperId);
		}
	} catch (error) {
		console.warn('Keeping PDFs stopped', error);
	} finally {
		keeping = false;
	}
}

export async function storePdf(paperId: number, file: File): Promise<void> {
	linked.add(paperId);
	await writeBytes(fileOf(paperId), new Uint8Array(await file.arrayBuffer()));
	track();
}

export async function pdfToUpload(paperId: number): Promise<Blob | undefined> {
	const content = await readBytes(fileOf(paperId));
	return content && new Blob([content as BlobPart], { type: 'application/pdf' });
}

declare global {
	interface Window {
		citadelAndroid?: { openPdf: (path: string) => void };
	}
}

// One not kept yet comes right away, while there is a connection, and stays on the device.
export async function openPdf(paperId: number, title: string | undefined, version?: string) {
	if (!onDevice(paperId) && version) {
		showToast('Downloading the PDF…');
		try {
			if (!(await download(paperId, version))) {
				showToast("The server couldn't hand out the PDF.");
				return;
			}
		} catch (error) {
			if (!(error instanceof Unreachable)) throw error;
			showToast("This PDF isn't on the device yet, and there's no connection.");
			return;
		}
	}
	const path = await readingCopy(fileOf(paperId), title ?? fileOf(paperId));
	if (!path) {
		showToast("This PDF isn't on the device yet.");
		return;
	}
	if (window.citadelAndroid) {
		window.citadelAndroid.openPdf(path);
		return;
	}
	const { openPath } = await import('@tauri-apps/plugin-opener');
	await openPath(path);
}
