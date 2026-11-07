import { getGetApiPapersPaperIdPdfUrl } from '#lib/api/generated/client.ts';
import type { SyncedPaper } from '#lib/api/generated/model/index.ts';
import { showToast } from '#lib/ui/toast.svelte.ts';
import { readBytes, readingCopy, readJson, removeFile, writeBytes, writeJson } from './files.ts';

const versionsFile = 'pdfs.json';
const fileOf = (paperId: number) => `paper-${paperId}.pdf`;

// The version of each PDF that came from the server.
let versions: Record<string, string> = {};

export async function loadPdfs(): Promise<void> {
	versions = (await readJson<typeof versions>(versionsFile)) ?? {};
}

export async function dropPdf(paperId: number): Promise<void> {
	await removeFile(fileOf(paperId));
	const { [paperId]: _gone, ...rest } = versions;
	versions = rest;
	await writeJson(versionsFile, versions);
}

let keeping = false;

// A copy of every PDF of the library and of those still to upload, and of none other.
export async function keepPdfs(papers: SyncedPaper[], uploading: number[]): Promise<void> {
	if (keeping) return;
	keeping = true;
	try {
		for (const { paper, pdf } of papers) {
			if (!pdf || versions[paper.paperId] === pdf) continue;
			const response = await fetch(getGetApiPapersPaperIdPdfUrl(paper.paperId));
			if (!response.ok) continue;
			await writeBytes(fileOf(paper.paperId), new Uint8Array(await response.arrayBuffer()));
			versions = { ...versions, [paper.paperId]: pdf };
			await writeJson(versionsFile, versions);
		}
		const held = new Set(papers.filter((p) => p.pdf).map((p) => p.paper.paperId));
		for (const paperId of uploading) held.add(paperId);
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
	await writeBytes(fileOf(paperId), new Uint8Array(await file.arrayBuffer()));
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

export async function openPdf(paperId: number, title: string | undefined): Promise<void> {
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
